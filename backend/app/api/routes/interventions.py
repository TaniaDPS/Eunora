from datetime import UTC, datetime
from uuid import UUID

from fastapi import APIRouter, Response, status
from sqlalchemy import false, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.core.errors import NotFoundError
from app.domain.enums import ConsentType, InterventionStatus
from app.models import (
    AnonymousProfile,
    Intervention,
    InterventionFeedback,
    InterventionPreference,
    InterventionResponseEvent,
)
from app.schemas.mvp import (
    FeedbackCreate,
    FeedbackRead,
    InterventionRead,
    InterventionResponse,
    InterventionResponseEventRead,
)
from app.services.consents import consent_is_active
from app.services.general_usage_rules import general_delivery_filter
from app.services.interventions import record_intervention_response
from app.services.metrics import intervention_delivery_allowed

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
    deliverable_only: bool = False,
) -> list[Intervention]:
    statement = select(Intervention).where(Intervention.profile_id == profile.id)
    if deliverable_only:
        # Serialize this eligibility snapshot with changes to consent/preferences/intention.
        await db.scalar(
            select(AnonymousProfile.id).where(AnonymousProfile.id == profile.id).with_for_update()
        )
        now = datetime.now(UTC)
        preference = await db.get(InterventionPreference, profile.id, populate_existing=True)
        allowed = (
            preference is not None
            and intervention_delivery_allowed(preference, now)
            and await consent_is_active(db, profile.id, ConsentType.USAGE_METRICS_PROCESSING)
        )
        if not allowed:
            statement = statement.where(false())
        else:
            assert preference is not None
            statement = statement.where(
                await general_delivery_filter(db, profile.id, preference, now),
                or_(
                    Intervention.status == InterventionStatus.PENDING,
                    (Intervention.status == InterventionStatus.POSTPONED)
                    & (Intervention.postponed_until <= now),
                ),
            )
    return await paginate_collection(
        db,
        statement.order_by(Intervention.generated_at.desc(), Intervention.id.desc()),
        pagination,
        response,
    )


@router.get(
    "/{intervention_id}",
    response_model=InterventionRead,
    responses=error_responses(401, 404, 422),
)
async def get_intervention(
    intervention_id: UUID, profile: CurrentProfile, db: DatabaseSession
) -> Intervention:
    return await _owned_intervention(db, profile.id, intervention_id)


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
    profile: CurrentProfile,
    db: DatabaseSession,
) -> Intervention:
    return await record_intervention_response(
        db=db,
        profile_id=profile.id,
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
) -> InterventionFeedback:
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
    else:
        feedback.rating = payload.rating
        feedback.false_positive = payload.false_positive
    await db.commit()
    await db.refresh(feedback)
    return feedback
