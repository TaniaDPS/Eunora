"""Optional optimistic guards for delayed product edits; no unguarded replay."""

from datetime import UTC, datetime
from typing import Annotated, Any
from uuid import UUID

from fastapi import Header, Request
from sqlalchemy import select

from app.api.dependencies import CurrentAnonymousSession, CurrentProfile, DatabaseSession
from app.core.errors import AppError, ConflictError, NotFoundError
from app.models import (
    AgendaItem,
    Goal,
    GoalTask,
    Habit,
    InterventionPreference,
    PersonalMessage,
)
from app.services.ownership import lock_owner
from app.services.sessions import lock_active_session, require_active_session


async def require_active_content_session(
    request: Request, session: CurrentAnonymousSession, db: DatabaseSession
) -> None:
    if request.method == "GET":
        # Reads hold only the session lock; they never acquire the owner lock afterwards.
        await require_active_session(db, session.profile_id, session.id, lock=True)
    else:
        await lock_active_session(db, session.profile_id, session.id)


async def require_unchanged(
    request: Request,
    db: DatabaseSession,
    profile: CurrentProfile,
    if_match: Annotated[
        str | None,
        Header(description="Expected updated_at (ISO 8601); stale values return 409."),
    ] = None,
) -> None:
    if if_match is None or request.method not in {"PATCH", "DELETE"}:
        return
    try:
        expected = datetime.fromisoformat(if_match.strip('"').replace("Z", "+00:00"))
        if expected.tzinfo is None:
            raise ValueError("timezone required")
    except ValueError as error:
        raise AppError(
            422, "invalid_precondition", "If-Match requires an aware updated_at"
        ) from error
    models = {
        "task_id": GoalTask,
        "goal_id": Goal,
        "habit_id": Habit,
        "agenda_item_id": AgendaItem,
        "message_id": PersonalMessage,
    }
    model: Any = next((value for key, value in models.items() if key in request.path_params), None)
    await lock_owner(db, profile.id)
    row: Any
    if model is None:
        if not request.url.path.endswith("/intervention-preferences"):
            raise AppError(422, "invalid_precondition", "This resource does not support If-Match")
        row = await db.scalar(
            select(InterventionPreference).where(InterventionPreference.profile_id == profile.id)
        )
    else:
        name = next(key for key, value in models.items() if value == model)
        try:
            identifier = UUID(request.path_params[name])
        except ValueError as error:
            raise AppError(422, "invalid_resource", "Resource identifier must be a UUID") from error
        row = await db.scalar(
            select(model).where(model.id == identifier, model.profile_id == profile.id)
        )
    if row is None:
        raise NotFoundError("Conditional resource")
    actual = row.updated_at
    if actual.tzinfo is None:
        actual = actual.replace(tzinfo=UTC)
    if actual != expected:
        raise ConflictError(
            "Resource changed since this operation was prepared; reload before editing"
        )
