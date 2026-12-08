import hashlib
import json
from datetime import UTC, datetime
from uuid import UUID

from pydantic import BaseModel, ValidationError
from sqlalchemy import case, func, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError, ConflictError, NotFoundError
from app.models import Goal, GoalTask, Habit, PersonalMessage
from app.models.progress_events import ProgressEvent
from app.schemas.goals import (
    GoalConfig,
    GoalCreate,
    GoalPatch,
    GoalRead,
    TaskCreate,
    TaskPatch,
    TaskUpdateConfig,
)
from app.services.ownership import lock_owner
from app.services.synced_titles import (
    CONTENT_PATCH_FIELDS,
    apply_content_changes,
    content_changes,
    present_content,
    require_content_account,
)

GOAL_CONTENT = frozenset({"title", "category", "timeframe"})
TASK_CONTENT = frozenset({"title"})


async def owned_goal(
    db: AsyncSession, profile_id: UUID, goal_id: UUID, *, lock: bool = False
) -> Goal:
    if lock:
        await lock_owner(db, profile_id)
    query = select(Goal).where(Goal.profile_id == profile_id, Goal.id == goal_id)
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    goal = await db.scalar(query)
    if goal is None:
        raise NotFoundError("Goal")
    return goal


async def available_goal(db: AsyncSession, profile_id: UUID, goal_id: UUID) -> Goal:
    # Caller holds the owner lock, including habit writes.
    goal = await owned_goal(db, profile_id, goal_id)
    if goal.archived_at is not None:
        raise ConflictError("An archived goal cannot accept new relations")
    return goal


def fingerprint(
    payload: BaseModel, client_key: str, *, extra_exclude: tuple[str, ...] = (), **context: str
) -> str:
    canonical = json.dumps(
        {**payload.model_dump(mode="json", exclude={client_key, *extra_exclude}), **context},
        sort_keys=True,
        separators=(",", ":"),
    )
    return hashlib.sha256(canonical.encode()).hexdigest()


def validated_patch[ConfigT: BaseModel](
    current: ConfigT, payload: BaseModel, *, exclude: set[str] | frozenset[str] | None = None
) -> ConfigT:
    merged = current.model_dump()
    merged.update(payload.model_dump(exclude_unset=True, exclude=set(exclude or ())))
    try:
        return type(current).model_validate(merged)
    except ValidationError as exc:
        raise AppError(422, "validation_error", "The resulting configuration is invalid") from exc


def set_completion(
    db: AsyncSession, resource: Goal | GoalTask, is_completed: bool, occurred_at: datetime
) -> None:
    """Stage state and event together; caller holds owner locks and validates archives."""
    # Preserve timestamp on identical mark/unmark, including empty PATCH.
    if is_completed == (resource.completed_at is not None):
        return
    resource.completed_at = occurred_at if is_completed else None
    db.add(
        ProgressEvent(
            profile_id=resource.profile_id,
            goal_id=resource.goal_id if isinstance(resource, GoalTask) else resource.id,
            task_id=resource.id if isinstance(resource, GoalTask) else None,
            is_completed=is_completed,
            occurred_at=occurred_at,
        )
    )


def apply_config(
    db: AsyncSession,
    resource: Goal | GoalTask,
    config: GoalConfig | TaskUpdateConfig,
    occurred_at: datetime,
) -> None:
    for name, value in config.model_dump(exclude={"is_completed"}).items():
        setattr(resource, name, value)
    set_completion(db, resource, config.is_completed, occurred_at)


async def goal_reads(db: AsyncSession, profile_id: UUID, goals: list[Goal]) -> list[GoalRead]:
    if not goals:
        return []
    rows = await db.execute(
        select(
            GoalTask.goal_id,
            func.count(GoalTask.id),
            func.sum(case((GoalTask.completed_at.is_not(None), 1), else_=0)),
        )
        .where(
            GoalTask.profile_id == profile_id,
            GoalTask.archived_at.is_(None),
            GoalTask.goal_id.in_([goal.id for goal in goals]),
        )
        .group_by(GoalTask.goal_id)
    )
    counts = {goal_id: (int(total), int(done)) for goal_id, total, done in rows}
    result = []
    for goal in goals:
        total, done = counts.get(goal.id, (0, 0))
        result.append(
            GoalRead.model_validate(goal).model_copy(
                update={
                    "total_tasks": total,
                    "completed_tasks": done,
                    "progress_percentage": (done * 200 + total) // (2 * total) if total else 0,
                }
            )
        )
    return result


async def create_goal(db: AsyncSession, profile_id: UUID, payload: GoalCreate) -> tuple[Goal, bool]:
    await lock_owner(db, profile_id)
    content = present_content(payload, GOAL_CONTENT)
    if content:
        await require_content_account(db, profile_id)
    # Omitted/null content must hash exactly as it did before its introduction.
    digest = fingerprint(
        payload, "client_goal_id", extra_exclude=tuple(GOAL_CONTENT - content.keys())
    )
    previous = await db.scalar(
        select(Goal).where(
            Goal.profile_id == profile_id, Goal.client_goal_id == payload.client_goal_id
        )
    )
    if previous is not None:
        if previous.creation_fingerprint != digest:
            raise ConflictError("client_goal_id was already used with different content")
        return previous, True
    goal = Goal(profile_id=profile_id, creation_fingerprint=digest, **payload.model_dump())
    db.add(goal)
    await db.flush()
    await db.refresh(goal)
    await db.commit()
    return goal, False


async def update_goal(
    db: AsyncSession, profile_id: UUID, goal_id: UUID, payload: GoalPatch, *, has_if_match: bool
) -> Goal:
    goal = await owned_goal(db, profile_id, goal_id, lock=True)
    if goal.archived_at is not None:
        raise ConflictError("An archived goal cannot be modified")
    config = validated_patch(
        GoalConfig(
            label_kind=goal.label_kind,
            label_key=goal.label_key,
            is_completed=goal.completed_at is not None,
        ),
        payload,
        exclude=GOAL_CONTENT | CONTENT_PATCH_FIELDS,
    )
    changes = await content_changes(db, goal, payload, GOAL_CONTENT, has_if_match=has_if_match)
    apply_content_changes(goal, changes)
    occurred_at = datetime.now(UTC)
    apply_config(db, goal, config, occurred_at)
    await db.flush()
    await db.refresh(goal)
    await db.commit()
    return goal


async def archive_goal(db: AsyncSession, profile_id: UUID, goal_id: UUID) -> None:
    goal = await owned_goal(db, profile_id, goal_id, lock=True)
    now = datetime.now(UTC)
    if goal.archived_at is None:
        goal.archived_at = now
    # Repeat the cleanup for goals archived before their dependents were unlinked.
    for model in (Habit, PersonalMessage):
        await db.execute(
            update(model)
            .where(model.profile_id == profile_id, model.goal_id == goal_id)
            .values(goal_id=None, updated_at=now)
            .execution_options(synchronize_session="fetch")
        )
    await db.commit()


async def owned_task(
    db: AsyncSession, profile_id: UUID, goal_id: UUID, task_id: UUID, *, lock: bool = False
) -> tuple[Goal, GoalTask]:
    goal = await owned_goal(db, profile_id, goal_id, lock=lock)
    query = select(GoalTask).where(
        GoalTask.profile_id == profile_id, GoalTask.goal_id == goal_id, GoalTask.id == task_id
    )
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    task = await db.scalar(query)
    if task is None:
        raise NotFoundError("Goal task")
    return goal, task


async def create_task(
    db: AsyncSession, profile_id: UUID, goal_id: UUID, payload: TaskCreate
) -> tuple[GoalTask, bool]:
    goal = await owned_goal(db, profile_id, goal_id, lock=True)
    content = present_content(payload, TASK_CONTENT)
    if content:
        await require_content_account(db, profile_id)
    digest = fingerprint(
        payload,
        "client_task_id",
        extra_exclude=tuple(TASK_CONTENT - content.keys()),
        goal_id=str(goal_id),
    )
    previous = await db.scalar(
        select(GoalTask).where(
            GoalTask.profile_id == profile_id, GoalTask.client_task_id == payload.client_task_id
        )
    )
    if previous is not None:
        if previous.creation_fingerprint != digest:
            raise ConflictError("client_task_id was already used with different content")
        return previous, True
    if goal.archived_at is not None:
        raise ConflictError("An archived goal cannot accept new tasks")
    task = GoalTask(
        profile_id=profile_id, goal_id=goal_id, creation_fingerprint=digest, **payload.model_dump()
    )
    db.add(task)
    await db.flush()
    await db.refresh(task)
    await db.commit()
    return task, False


async def update_task(
    db: AsyncSession,
    profile_id: UUID,
    goal_id: UUID,
    task_id: UUID,
    payload: TaskPatch,
    *,
    has_if_match: bool,
) -> GoalTask:
    goal, task = await owned_task(db, profile_id, goal_id, task_id, lock=True)
    if goal.archived_at is not None or task.archived_at is not None:
        raise ConflictError("Archived goals and tasks cannot be modified")
    config = validated_patch(
        TaskUpdateConfig(
            label_kind=task.label_kind,
            label_key=task.label_key,
            position=task.position,
            is_completed=task.completed_at is not None,
        ),
        payload,
        exclude=TASK_CONTENT | CONTENT_PATCH_FIELDS,
    )
    changes = await content_changes(db, task, payload, TASK_CONTENT, has_if_match=has_if_match)
    apply_content_changes(task, changes)
    occurred_at = datetime.now(UTC)
    apply_config(db, task, config, occurred_at)
    await db.flush()
    await db.refresh(task)
    await db.commit()
    return task


async def archive_task(db: AsyncSession, profile_id: UUID, goal_id: UUID, task_id: UUID) -> None:
    goal, task = await owned_task(db, profile_id, goal_id, task_id, lock=True)
    if task.archived_at is None:
        if goal.archived_at is not None:
            raise ConflictError("An archived goal's tasks cannot be modified")
        task.archived_at = datetime.now(UTC)
    await db.commit()
