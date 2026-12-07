from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError, ConflictError
from app.models.accounts import Account
from app.models.goals import Goal
from app.models.habits import Habit
from app.schemas.synced_titles import TitlePatch


async def require_title_account(db: AsyncSession, profile_id: UUID) -> None:
    """Check the authenticated owner's account while holding the owner lock."""
    if await db.scalar(select(Account.profile_id).where(Account.profile_id == profile_id)) is None:
        raise AppError(403, "account_required", "Syncing a title requires a registered account")


async def apply_title_patch(
    db: AsyncSession, resource: Goal | Habit, payload: TitlePatch, *, has_if_match: bool
) -> None:
    if payload.title is None and payload.title_if_missing is None:
        return
    await require_title_account(db, resource.profile_id)
    if payload.title is not None:
        if not has_if_match:
            raise ConflictError("Editing a title requires If-Match with the observed updated_at")
        resource.title = payload.title
    elif resource.title is None:
        resource.title = payload.title_if_missing
