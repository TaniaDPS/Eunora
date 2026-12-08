from uuid import UUID

from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError, ConflictError
from app.domain.synced_content import CLEARED_CONTENT_BITS
from app.models.accounts import Account
from app.models.agenda import AgendaItem
from app.models.goals import Goal, GoalTask
from app.models.habits import Habit
from app.schemas.synced_titles import ContentPatch, TitleBackfill

type ContentResource = Goal | GoalTask | Habit | AgendaItem
CONTENT_PATCH_FIELDS = {"title_if_missing", "content_if_missing"}


async def require_content_account(db: AsyncSession, profile_id: UUID) -> None:
    """Check the authenticated owner's account while holding the owner lock."""
    if await db.scalar(select(Account.profile_id).where(Account.profile_id == profile_id)) is None:
        raise AppError(
            403, "account_required", "Syncing personal content requires a registered account"
        )


def present_content(payload: BaseModel, fields: frozenset[str]) -> dict[str, object]:
    return payload.model_dump(include=set(fields), exclude_none=True)


async def content_changes[BackfillT: TitleBackfill](
    db: AsyncSession,
    resource: ContentResource,
    payload: ContentPatch[BackfillT],
    fields: frozenset[str],
    *,
    has_if_match: bool,
) -> dict[str, object]:
    historical = payload.content_if_missing
    if historical is not None or payload.title_if_missing is not None:
        await require_content_account(db, resource.profile_id)
        cleared = getattr(resource, "cleared_content_fields", ())
        values = (
            historical.model_dump(exclude_unset=True)
            if historical is not None
            else {"title": payload.title_if_missing}
        )
        return {
            field: value
            for field, value in values.items()
            if getattr(resource, field) is None and field not in cleared
        }

    values = payload.model_dump(include=set(fields), exclude_unset=True)
    if payload.title is None:
        values.pop("title", None)
    if values:
        await require_content_account(db, resource.profile_id)
        if not has_if_match:
            raise ConflictError(
                "Editing synchronized content requires If-Match with the observed updated_at"
            )
    return values


def apply_content_changes(resource: ContentResource, values: dict[str, object]) -> None:
    for field, value in values.items():
        setattr(resource, field, value)
    if not values or isinstance(resource, GoalTask):
        return
    mask = resource.cleared_content_mask or 0
    for field, value in values.items():
        bit = CLEARED_CONTENT_BITS.get(field, 0)
        mask = mask | bit if value is None else mask & ~bit
    resource.cleared_content_mask = mask or None
