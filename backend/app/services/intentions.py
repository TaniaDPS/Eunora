from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError, ConflictError, NotFoundError
from app.domain.enums import IntentionStatus
from app.domain.intention_limits import validate_intention_window
from app.models import Intention
from app.schemas.mvp import IntentionUpdate


async def get_owned_intention(
    db: AsyncSession,
    profile_id: UUID,
    intention_id: UUID,
    *,
    for_update: bool = False,
) -> Intention:
    statement = select(Intention).where(
        Intention.id == intention_id, Intention.profile_id == profile_id
    )
    if for_update:
        statement = statement.with_for_update().execution_options(populate_existing=True)
    intention = await db.scalar(statement)
    if intention is None:
        raise NotFoundError("Intention")
    return intention


async def update_owned_intention(
    db: AsyncSession,
    profile_id: UUID,
    intention_id: UUID,
    payload: IntentionUpdate,
) -> Intention:
    intention = await get_owned_intention(db, profile_id, intention_id, for_update=True)
    changes = payload.model_dump(exclude_unset=True)
    if changes:
        if intention.status != IntentionStatus.PLANNED:
            raise ConflictError("A finalized intention cannot be modified")
        starts_at = changes.get("starts_at", intention.starts_at)
        ends_at = changes.get("ends_at", intention.ends_at)
        try:
            validate_intention_window(starts_at, ends_at)
        except ValueError as exc:
            raise AppError(422, "validation_error", str(exc)) from exc
        for field, value in changes.items():
            setattr(intention, field, value)
    await db.commit()
    await db.refresh(intention)
    return intention
