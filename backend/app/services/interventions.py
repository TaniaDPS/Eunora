from datetime import UTC, datetime
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import ConflictError, NotFoundError
from app.models import AnonymousProfile, Intervention, InterventionResponseEvent
from app.schemas.mvp import InterventionResponse
from app.services.focus import utc
from app.services.intervention_state import validate_intervention_transition


async def record_intervention_response(
    db: AsyncSession,
    profile_id: UUID,
    intervention_id: UUID,
    payload: InterventionResponse,
) -> Intervention:
    await db.scalar(
        select(AnonymousProfile.id).where(AnonymousProfile.id == profile_id).with_for_update()
    )
    intervention = await db.scalar(
        select(Intervention)
        .where(
            Intervention.id == intervention_id,
            Intervention.profile_id == profile_id,
        )
        .with_for_update()
        .execution_options(populate_existing=True)
    )

    if intervention is None:
        raise NotFoundError("Intervention")

    existing_event = await db.scalar(
        select(InterventionResponseEvent).where(
            InterventionResponseEvent.profile_id == profile_id,
            InterventionResponseEvent.client_response_id == payload.client_response_id,
        )
    )

    if existing_event is not None:
        same_response = (
            existing_event.intervention_id == intervention_id
            and existing_event.action == payload.action
            and (
                utc(existing_event.postponed_until)
                if existing_event.postponed_until is not None
                else None
            )
            == payload.postponed_until
        )

        if not same_response:
            raise ConflictError("client_response_id was already used with different content")

        await db.commit()
        return intervention

    now = datetime.now(UTC)

    validate_intervention_transition(
        current_status=intervention.status,
        current_postponed_until=utc(intervention.postponed_until)
        if intervention.postponed_until is not None
        else None,
        next_status=payload.action,
        next_postponed_until=payload.postponed_until,
        now=now,
    )

    intervention.status = payload.action
    intervention.responded_at = now
    intervention.postponed_until = payload.postponed_until

    db.add(
        InterventionResponseEvent(
            profile_id=profile_id,
            intervention_id=intervention.id,
            client_response_id=payload.client_response_id,
            action=payload.action,
            responded_at=now,
            postponed_until=payload.postponed_until,
        )
    )

    await db.commit()
    await db.refresh(intervention)
    return intervention
