from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import NotFoundError
from app.models import AnonymousProfile


async def lock_owner(db: AsyncSession, profile_id: UUID) -> None:
    """Serialize owner mutations before locking any child resource."""
    if (
        await db.scalar(
            select(AnonymousProfile.id).where(AnonymousProfile.id == profile_id).with_for_update()
        )
        is None
    ):
        raise NotFoundError("Profile")
