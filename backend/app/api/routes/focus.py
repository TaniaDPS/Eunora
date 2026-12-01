import hashlib
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

from fastapi import APIRouter, Response, status
from pydantic import AwareDatetime
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.core.errors import AppError, ConflictError, NotFoundError
from app.domain.enums import FocusOutcome, IntentionStatus
from app.models import AnonymousProfile, FocusEvent, FocusSession
from app.schemas.mvp import (
    FocusEventCreate,
    FocusEventRead,
    FocusSessionCreate,
    FocusSessionFinish,
    FocusSessionRead,
)
from app.services.focus import focus_reads, owned_focus, record_focus_event, validate_focus_source
from app.services.intentions import get_owned_intention

router = APIRouter(prefix="/focus-sessions")


@router.post(
    "",
    response_model=FocusSessionRead,
    status_code=status.HTTP_201_CREATED,
    dependencies=[profile_limit("focus-start", 60)],
    responses={
        200: {
            "model": FocusSessionRead,
            "description": "Idempotent replay of an existing focus session",
        },
        **error_responses(401, 404, 409, 422, 429, 503),
    },
)
async def start_focus_session(
    payload: FocusSessionCreate,
    profile: CurrentProfile,
    db: DatabaseSession,
    response: Response,
) -> FocusSessionRead:
    # Serializa los inicios de foco del mismo perfil.
    locked_profile_id = await db.scalar(
        select(AnonymousProfile.id).where(AnonymousProfile.id == profile.id).with_for_update()
    )
    if locked_profile_id is None:
        raise NotFoundError("Profile")

    # Un replay se resuelve antes de validar intención o foco activo.
    existing = await db.scalar(
        select(FocusSession).where(
            FocusSession.profile_id == profile.id,
            FocusSession.client_focus_id == payload.client_focus_id,
        )
    )

    if existing is not None:
        same_content = (
            existing.intention_id == payload.intention_id
            and existing.category == payload.category.value
            and existing.category_taxonomy_version == payload.category_taxonomy_version.value
            and existing.planned_duration_seconds == payload.planned_duration_seconds
            and existing.goal_task_id == payload.goal_task_id
            and existing.agenda_item_id == payload.agenda_item_id
        )

        if not same_content:
            raise ConflictError("client_focus_id was already used with different content")

        response.status_code = status.HTTP_200_OK
        await db.commit()
        return (await focus_reads(db, profile.id, [existing]))[0]

    # Una nueva operación no puede crear un segundo foco activo.
    active_id = await db.scalar(
        select(FocusSession.id)
        .where(
            FocusSession.profile_id == profile.id,
            FocusSession.outcome == FocusOutcome.ACTIVE,
        )
        .limit(1)
    )

    if active_id is not None:
        raise ConflictError("A focus session is already active")
    now = datetime.now(UTC)
    if payload.intention_id is None:
        focus_session = FocusSession(
            profile_id=profile.id,
            **payload.model_dump(),
            started_at=now,
        )
    else:
        intention = await get_owned_intention(
            db,
            profile.id,
            payload.intention_id,
            for_update=True,
        )

        if intention.status != IntentionStatus.PLANNED:
            raise ConflictError("A finalized intention cannot start new focus sessions")

        # SQLite puede perder la zona horaria en algunas pruebas.
        # Los instantes almacenados por el backend se interpretan en UTC.
        starts_at = intention.starts_at
        if starts_at.tzinfo is None:
            starts_at = starts_at.replace(tzinfo=UTC)
        else:
            starts_at = starts_at.astimezone(UTC)

        ends_at = intention.ends_at
        if ends_at is not None:
            if ends_at.tzinfo is None:
                ends_at = ends_at.replace(tzinfo=UTC)
            else:
                ends_at = ends_at.astimezone(UTC)

        if now < starts_at or (ends_at is not None and now >= ends_at):
            raise ConflictError("Intention is outside its scheduled interval")

        if (
            ends_at is not None
            and now + timedelta(seconds=payload.planned_duration_seconds) > ends_at
        ):
            raise ConflictError("Focus session exceeds intention interval")

        if (
            payload.category.value != intention.category
            or payload.category_taxonomy_version.value != intention.category_taxonomy_version
        ):
            raise ConflictError("Focus category and taxonomy must match intention")

        focus_session = FocusSession(
            profile_id=profile.id,
            client_focus_id=payload.client_focus_id,
            intention_id=intention.id,
            category=intention.category,
            category_taxonomy_version=intention.category_taxonomy_version,
            planned_duration_seconds=payload.planned_duration_seconds,
            started_at=now,
        )

    await validate_focus_source(db, profile.id, payload.goal_task_id, payload.agenda_item_id)
    focus_session.goal_task_id = payload.goal_task_id
    focus_session.agenda_item_id = payload.agenda_item_id
    focus_session.timing_version = "focus-v1"
    db.add(focus_session)
    await db.flush()
    db.add(
        FocusEvent(
            profile_id=profile.id,
            focus_session_id=focus_session.id,
            client_event_id=uuid4(),
            sequence=1,
            action="start",
            phase_after="work",
            occurred_at=now,
            received_at=now,
            payload_fingerprint=hashlib.sha256(payload.model_dump_json().encode()).hexdigest(),
        )
    )
    await db.commit()
    await db.refresh(focus_session)

    return (await focus_reads(db, profile.id, [focus_session]))[0]


@router.get(
    "/active",
    response_model=FocusSessionRead,
    responses=error_responses(401, 404),
)
async def get_active_focus_session(
    profile: CurrentProfile,
    db: DatabaseSession,
) -> FocusSessionRead:
    focus_session = await db.scalar(
        select(FocusSession)
        .where(
            FocusSession.profile_id == profile.id,
            FocusSession.outcome == FocusOutcome.ACTIVE,
        )
        .limit(1)
    )

    if focus_session is None:
        raise NotFoundError("Active focus session")

    return (await focus_reads(db, profile.id, [focus_session]))[0]


@router.get(
    "",
    response_model=list[FocusSessionRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 422)},
)
async def list_focus_sessions(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
    outcome: FocusOutcome | None = None,
    client_focus_id: UUID | None = None,
    started_from: AwareDatetime | None = None,
    started_until: AwareDatetime | None = None,
) -> list[FocusSessionRead]:
    if started_from is not None and started_until is not None and started_until <= started_from:
        raise AppError(422, "validation_error", "started_until must follow started_from")
    query = select(FocusSession).where(FocusSession.profile_id == profile.id)
    if outcome is not None:
        query = query.where(FocusSession.outcome == outcome)
    if client_focus_id is not None:
        query = query.where(FocusSession.client_focus_id == client_focus_id)
    if started_from is not None:
        query = query.where(FocusSession.started_at >= started_from)
    if started_until is not None:
        query = query.where(FocusSession.started_at < started_until)
    sessions = await paginate_collection(
        db,
        query.order_by(FocusSession.started_at.desc(), FocusSession.id.desc()),
        pagination,
        response,
    )
    return await focus_reads(db, profile.id, sessions)


@router.get(
    "/{focus_session_id}",
    response_model=FocusSessionRead,
    responses=error_responses(401, 404, 422),
)
async def get_focus_session(
    focus_session_id: UUID,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> FocusSessionRead:
    return (
        await focus_reads(db, profile.id, [await owned_focus(db, profile.id, focus_session_id)])
    )[0]


@router.get(
    "/{focus_session_id}/events",
    response_model=list[FocusEventRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 404, 422)},
)
async def list_focus_events(
    focus_session_id: UUID,
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
) -> list[FocusEvent]:
    await owned_focus(db, profile.id, focus_session_id)
    return await paginate_collection(
        db,
        select(FocusEvent)
        .where(FocusEvent.profile_id == profile.id, FocusEvent.focus_session_id == focus_session_id)
        .order_by(FocusEvent.sequence),
        pagination,
        response,
    )


@router.post(
    "/{focus_session_id}/events",
    response_model=FocusEventRead,
    status_code=201,
    dependencies=[profile_limit("focus-event", 120)],
    responses={
        200: {"model": FocusEventRead, "description": "Identical event replay"},
        **error_responses(401, 404, 409, 422, 429, 503),
    },
)
async def add_focus_event(
    focus_session_id: UUID,
    payload: FocusEventCreate,
    profile: CurrentProfile,
    db: DatabaseSession,
    response: Response,
) -> FocusEvent:
    event, replayed = await record_focus_event(db, profile.id, focus_session_id, payload)
    if replayed:
        response.status_code = 200
    return event


@router.patch(
    "/{focus_session_id}/finish",
    response_model=FocusSessionRead,
    responses=error_responses(401, 404, 409, 422),
)
async def finish_focus_session(
    focus_session_id: UUID,
    payload: FocusSessionFinish,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> FocusSessionRead:
    await record_focus_event(db, profile.id, focus_session_id, payload)
    return (
        await focus_reads(db, profile.id, [await owned_focus(db, profile.id, focus_session_id)])
    )[0]
