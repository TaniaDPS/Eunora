from datetime import UTC, datetime
from uuid import UUID

from fastapi import APIRouter, Response, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.dependencies import CurrentAnonymousSession, CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.core.config import settings
from app.core.errors import AppError, ConflictError, NotFoundError
from app.domain.enums import ConsentType, DetectionContextType, InterventionStatus
from app.domain.requested_interventions import (
    MANUAL_PREFIX,
    MANUAL_STRATEGY,
    MANUAL_VERSION,
    PRESET_MESSAGES,
)
from app.models import (
    Intervention,
    InterventionFeedback,
    InterventionResponseEvent,
    UsageMetric,
)
from app.schemas.mvp import (
    FeedbackCreate,
    FeedbackRead,
    InterventionRead,
    InterventionResponse,
    InterventionResponseEventRead,
    RequestedInterventionCreate,
)
from app.services.consents import latest_consent_event, require_usage_metrics_consent
from app.services.intervention_delivery import (
    DeliveryChannel,
    delivery_reads,
    delivery_statement,
)
from app.services.interventions import record_intervention_response
from app.services.ownership import lock_owner
from app.services.sessions import lock_active_session

router = APIRouter(prefix="/interventions")


async def _owned_intervention(
    db: AsyncSession,
    profile_id: UUID,
    intervention_id: UUID,
    *,
    for_update: bool = False,
) -> Intervention:
    statement = select(Intervention).where(
        Intervention.id == intervention_id,
        Intervention.profile_id == profile_id,
    )

    if for_update:
        statement = statement.with_for_update().execution_options(populate_existing=True)

    intervention = await db.scalar(statement)

    if intervention is None:
        raise NotFoundError("Intervention")

    return intervention


@router.get(
    "",
    response_model=list[InterventionRead],
    description=(
        "Owner history by default. deliverable_only returns current eligibility snapshots, "
        "not delivery receipts. delivery_channel=android additionally requires the notification "
        "preference, never attests Android permission. "
        "Revalidate the individual ID before publishing."
    ),
    responses={
        **PAGINATION_RESPONSES,
        **error_responses(401, 422),
    },
)
async def list_interventions(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
    session: CurrentAnonymousSession,
    deliverable_only: bool = False,
    delivery_channel: DeliveryChannel = "in_app",
) -> list[InterventionRead]:
    statement = select(Intervention).where(Intervention.profile_id == profile.id)
    preference = None
    if deliverable_only:
        await lock_active_session(db, profile.id, session.id)
    now = datetime.now(UTC)
    if deliverable_only:
        statement, preference = await delivery_statement(db, profile.id, now, delivery_channel)
    rows = await paginate_collection(
        db,
        statement.order_by(Intervention.generated_at.desc(), Intervention.id.desc()),
        pagination,
        response,
    )
    response.headers["Cache-Control"] = "no-store"
    if deliverable_only:
        return await delivery_reads(db, rows, preference, now, delivery_channel)
    return [InterventionRead.model_validate(row) for row in rows]


@router.post(
    "/requested",
    response_model=InterventionRead,
    status_code=status.HTTP_201_CREATED,
    dependencies=[profile_limit("intervention-requested", 12)],
    responses=error_responses(401, 403, 409, 422, 429, 503),
)
async def request_intervention(
    payload: RequestedInterventionCreate,
    profile: CurrentProfile,
    session: CurrentAnonymousSession,
    db: DatabaseSession,
) -> InterventionRead:
    # Link an existing general-use metric without changing its detector evidence.
    # The owner/session lock serializes requests with metric ingestion.
    await lock_active_session(db, profile.id, session.id)
    await require_usage_metrics_consent(db, profile.id)
    reason = MANUAL_PREFIX + payload.statement_key
    existing = await db.get(Intervention, payload.client_request_id)
    if existing is not None:
        if (
            existing.profile_id != profile.id
            or existing.strategy_name != MANUAL_STRATEGY
            or existing.reason_code != reason
        ):
            raise ConflictError("Request identifier already in use")
        result = InterventionRead.model_validate(existing)
        await db.commit()
        return result
    now = datetime.now(UTC)
    consent = await latest_consent_event(db, profile.id, ConsentType.USAGE_METRICS_PROCESSING)
    assert consent is not None
    if consent.notice_version != settings.usage_metrics_general_notice_version:
        raise AppError(403, "usage_metrics_consent_required", "General usage consent required")
    metric = await db.scalar(
        select(UsageMetric)
        .where(
            UsageMetric.profile_id == profile.id,
            UsageMetric.context_type == DetectionContextType.GENERAL_USAGE_V1,
            UsageMetric.coverage_complete.is_(True),
            UsageMetric.divergence_detected.is_(False),
            UsageMetric.observed_duration_seconds > 0,
            UsageMetric.window_end <= now,
            UsageMetric.window_start >= consent.occurred_at,
            ~select(Intervention.id).where(Intervention.usage_metric_id == UsageMetric.id).exists(),
        )
        .order_by(UsageMetric.window_end.desc(), UsageMetric.id.desc())
        .limit(1)
    )
    if metric is None:
        raise AppError(409, "no_available_usage_metric", "No available unused usage metric")
    row = Intervention(
        id=payload.client_request_id,
        profile_id=profile.id,
        usage_metric_id=metric.id,
        strategy_name=MANUAL_STRATEGY,
        strategy_version=MANUAL_VERSION,
        score=0.0,
        reason_code=reason,
        message=PRESET_MESSAGES[payload.statement_key],
        explanation=(
            "Solicitaste una sugerencia para la intención que elegiste. "
            "Se vinculó a un registro de uso existente, sin evaluar tu conducta."
        ),
        status=InterventionStatus.PENDING,
        generated_at=now,
    )
    db.add(row)
    await db.flush()
    result = InterventionRead.model_validate(row)
    await db.commit()
    return result


@router.get(
    "/{intervention_id}",
    response_model=InterventionRead,
    description=(
        "Owner history by default, with delivery=null. With deliverable_only=true, revalidate "
        "current eligibility and return a short delivery snapshot, or 404 if ineligible/not owned. "
        "A snapshot does not reserve or confirm notification publication."
    ),
    responses=error_responses(401, 404, 422),
)
async def get_intervention(
    intervention_id: UUID,
    profile: CurrentProfile,
    db: DatabaseSession,
    response: Response,
    session: CurrentAnonymousSession,
    deliverable_only: bool = False,
    delivery_channel: DeliveryChannel = "in_app",
) -> InterventionRead:
    response.headers["Cache-Control"] = "no-store"
    if not deliverable_only:
        return InterventionRead.model_validate(
            await _owned_intervention(db, profile.id, intervention_id)
        )
    await lock_active_session(db, profile.id, session.id)
    now = datetime.now(UTC)
    statement, preference = await delivery_statement(db, profile.id, now, delivery_channel)
    intervention = await db.scalar(statement.where(Intervention.id == intervention_id))
    if intervention is None:
        raise NotFoundError("Deliverable intervention")
    return (await delivery_reads(db, [intervention], preference, now, delivery_channel))[0]


@router.get(
    "/{intervention_id}/feedback",
    response_model=FeedbackRead | None,
    responses=error_responses(401, 404, 422),
)
async def get_feedback(
    intervention_id: UUID, profile: CurrentProfile, db: DatabaseSession
) -> InterventionFeedback | None:
    await _owned_intervention(db, profile.id, intervention_id)
    feedback: InterventionFeedback | None = await db.scalar(
        select(InterventionFeedback).where(
            InterventionFeedback.intervention_id == intervention_id,
            InterventionFeedback.profile_id == profile.id,
        )
    )
    return feedback


@router.post(
    "/{intervention_id}/responses",
    response_model=InterventionRead,
    dependencies=[profile_limit("intervention-response", 60)],
    responses=error_responses(401, 404, 409, 422, 429, 503),
)
async def respond_to_intervention(
    intervention_id: UUID,
    payload: InterventionResponse,
    session: CurrentAnonymousSession,
    db: DatabaseSession,
) -> InterventionRead:
    return await record_intervention_response(
        db=db,
        profile_id=session.profile_id,
        session_id=session.id,
        intervention_id=intervention_id,
        payload=payload,
    )


@router.get(
    "/{intervention_id}/responses",
    response_model=list[InterventionResponseEventRead],
    responses={
        **PAGINATION_RESPONSES,
        **error_responses(401, 404, 422),
    },
)
async def list_intervention_responses(
    intervention_id: UUID,
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
) -> list[InterventionResponseEvent]:
    await _owned_intervention(db, profile.id, intervention_id)
    return await paginate_collection(
        db,
        select(InterventionResponseEvent)
        .where(
            InterventionResponseEvent.intervention_id == intervention_id,
            InterventionResponseEvent.profile_id == profile.id,
        )
        .order_by(InterventionResponseEvent.responded_at.asc(), InterventionResponseEvent.id.asc()),
        pagination,
        response,
    )


@router.put(
    "/{intervention_id}/feedback",
    response_model=FeedbackRead,
    status_code=status.HTTP_200_OK,
    dependencies=[profile_limit("intervention-feedback", 30)],
    responses=error_responses(401, 404, 422, 429, 503),
)
async def save_feedback(
    intervention_id: UUID,
    payload: FeedbackCreate,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> FeedbackRead:
    # The feedback insert references the owner through a foreign key.
    try:
        await lock_owner(db, profile.id)
    except NotFoundError:
        raise NotFoundError("Intervention") from None
    await _owned_intervention(
        db,
        profile.id,
        intervention_id,
        for_update=True,
    )
    feedback = await db.scalar(
        select(InterventionFeedback).where(
            InterventionFeedback.intervention_id == intervention_id,
            InterventionFeedback.profile_id == profile.id,
        )
    )
    if feedback is None:
        feedback = InterventionFeedback(
            profile_id=profile.id, intervention_id=intervention_id, **payload.model_dump()
        )
        db.add(feedback)
        await db.flush()
    else:
        feedback.rating = payload.rating
        feedback.false_positive = payload.false_positive
    response = FeedbackRead.model_validate(feedback)
    await db.commit()
    return response
