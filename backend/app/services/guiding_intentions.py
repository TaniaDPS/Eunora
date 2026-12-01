from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import ConflictError, NotFoundError
from app.domain.enums import SuggestionFrequency
from app.models import AnonymousProfile, GuidingIntention, InterventionPreference
from app.schemas.mvp import GuidingIntentionCreate

FREQUENCY_LIMITS = {
    SuggestionFrequency.FREQUENT: 6,
    SuggestionFrequency.BALANCED: 4,
    SuggestionFrequency.CALM: 1,
}


@dataclass(frozen=True, slots=True)
class GuidingActivationResult:
    intention: GuidingIntention
    replayed: bool


async def activate_guiding_intention(
    db: AsyncSession, profile_id: UUID, payload: GuidingIntentionCreate
) -> GuidingActivationResult:
    # Shared with metric and consent writes, including the first activation.
    locked_id = await db.scalar(
        select(AnonymousProfile.id).where(AnonymousProfile.id == profile_id).with_for_update()
    )
    if locked_id is None:
        raise NotFoundError("Profile")
    existing = await db.scalar(
        select(GuidingIntention).where(
            GuidingIntention.profile_id == profile_id,
            GuidingIntention.client_guiding_intention_id == payload.client_guiding_intention_id,
        )
    )
    if existing is not None:
        if any(
            getattr(existing, field) != value
            for field, value in payload.model_dump(exclude={"client_guiding_intention_id"}).items()
        ):
            raise ConflictError(
                "client_guiding_intention_id was already used with different content"
            )
        # A historical replay must never reactivate a row or reset preferences.
        return GuidingActivationResult(existing, replayed=True)

    current = await db.scalar(
        select(GuidingIntention).where(
            GuidingIntention.profile_id == profile_id, GuidingIntention.ended_at.is_(None)
        )
    )
    started_at = datetime.now(UTC)
    if current is not None:
        previous_start = current.started_at
        if previous_start.tzinfo is None:  # SQLite strips the UTC offset in local tests.
            previous_start = previous_start.replace(tzinfo=UTC)
        if started_at <= previous_start:
            started_at = previous_start + timedelta(microseconds=1)
        current.ended_at = started_at
        # Release the partial unique index before inserting the new active row.
        await db.flush()

    intention = GuidingIntention(
        profile_id=profile_id, started_at=started_at, **payload.model_dump()
    )
    db.add(intention)
    preference = await db.get(InterventionPreference, profile_id)
    if preference is None:
        preference = InterventionPreference(profile_id=profile_id)
        db.add(preference)
    preference.max_per_24_hours = FREQUENCY_LIMITS[payload.suggestion_frequency]
    await db.commit()
    await db.refresh(intention)
    return GuidingActivationResult(intention, replayed=False)
