from datetime import timedelta
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError, ConflictError, NotFoundError
from app.db.base import utc_now
from app.models import FocusSession, Intervention
from app.models.exercise_executions import ExerciseExecution
from app.schemas.exercise_executions import ExerciseExecutionFinish, ExerciseExecutionStart
from app.services.ownership import lock_owner


async def owned_execution(
    db: AsyncSession, profile_id: UUID, execution_id: UUID
) -> ExerciseExecution:
    row = await db.get(ExerciseExecution, (execution_id, profile_id), populate_existing=True)
    if row is None:
        raise NotFoundError("Exercise execution")
    return row


async def start_execution(
    db: AsyncSession, profile_id: UUID, execution_id: UUID, payload: ExerciseExecutionStart
) -> ExerciseExecution:
    await lock_owner(db, profile_id)
    existing = await db.get(ExerciseExecution, (execution_id, profile_id))
    values = payload.model_dump()
    if existing is not None:
        if any(getattr(existing, key) != value for key, value in values.items()):
            raise ConflictError("Execution UUID already used with different start data")
        return existing
    if payload.started_at > utc_now() + timedelta(seconds=2):
        raise AppError(422, "invalid_start", "Execution cannot start in the future")
    for model, identifier in (
        (Intervention, payload.intervention_id),
        (FocusSession, payload.focus_session_id),
    ):
        if (
            identifier is not None
            and await db.scalar(
                select(model.id).where(model.id == identifier, model.profile_id == profile_id)
            )
            is None
        ):
            raise NotFoundError("Execution reference")
    row = ExerciseExecution(id=execution_id, profile_id=profile_id, **values)
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return row


async def finish_execution(
    db: AsyncSession, profile_id: UUID, execution_id: UUID, payload: ExerciseExecutionFinish
) -> ExerciseExecution:
    await lock_owner(db, profile_id)
    row = await owned_execution(db, profile_id, execution_id)
    values = payload.model_dump()
    if row.status != "active":
        if any(getattr(row, key) != value for key, value in values.items()):
            raise ConflictError("Execution already finished with different data")
        return row
    elapsed = (payload.ended_at - row.started_at).total_seconds()
    if elapsed < 0 or payload.ended_at > utc_now() + timedelta(seconds=2):
        raise AppError(422, "invalid_end", "Invalid execution end")
    if payload.effective_seconds is not None and payload.effective_seconds > elapsed + 2:
        raise AppError(422, "invalid_duration", "Effective duration exceeds elapsed time")
    for key, value in values.items():
        setattr(row, key, value)
    await db.commit()
    await db.refresh(row)
    return row
