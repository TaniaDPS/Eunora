from collections import defaultdict
from datetime import UTC, date, datetime, time, timedelta
from uuid import UUID

from sqlalchemy import Select, case, exists, or_, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import contains_eager, joinedload
from sqlalchemy.sql.elements import ColumnElement

from app.api.pagination import PaginationParams
from app.core.errors import AppError, ConflictError, NotFoundError
from app.domain.habits import HabitFrequency
from app.models import AgendaItem, Goal, GoalTask, Habit, HabitCompletion
from app.schemas.agenda import (
    AgendaConfig,
    AgendaCreate,
    AgendaDay,
    AgendaPatch,
    AgendaRead,
    AgendaReplacement,
    AgendaUpdateConfig,
    validate_local_interval,
)
from app.schemas.goals import TaskRead
from app.schemas.habits import DailyHabit, HabitRead
from app.services.goals import fingerprint, set_completion, validated_patch
from app.services.ownership import lock_owner


async def owned_item(
    db: AsyncSession, profile_id: UUID, item_id: UUID, *, lock: bool = False
) -> AgendaItem:
    if lock:
        await lock_owner(db, profile_id)
    query = (
        select(AgendaItem)
        .where(AgendaItem.profile_id == profile_id, AgendaItem.id == item_id)
        .options(joinedload(AgendaItem.task))
    )
    if lock:
        query = query.with_for_update(of=AgendaItem).execution_options(populate_existing=True)
    item = await db.scalar(query)
    if item is None:
        raise NotFoundError("Agenda item")
    return item


async def available_task(db: AsyncSession, profile_id: UUID, task_id: UUID) -> GoalTask:
    # Every caller already holds the profile lock, shared with goals, habits and deletion.
    row = (
        await db.execute(
            select(GoalTask, Goal.archived_at)
            .join(Goal, Goal.id == GoalTask.goal_id)
            .where(GoalTask.id == task_id, GoalTask.profile_id == profile_id)
            .with_for_update(of=GoalTask)
            .execution_options(populate_existing=True)
        )
    ).first()
    if row is None:
        raise NotFoundError("Goal task")
    task = row._tuple()[0]
    goal_archived_at = row._tuple()[1]
    if task.archived_at is not None or goal_archived_at is not None:
        raise ConflictError("Archived goals and tasks cannot be planned or modified")
    return task


def item_read(item: AgendaItem) -> AgendaRead:
    result = AgendaRead.model_validate(item)
    if item.task is not None:
        result.completed_at = item.task.completed_at
    return result


async def create_item(
    db: AsyncSession, profile_id: UUID, payload: AgendaCreate
) -> tuple[AgendaItem, bool]:
    digest = fingerprint(payload, "client_agenda_item_id")
    await lock_owner(db, profile_id)
    previous = await db.scalar(
        select(AgendaItem)
        .where(
            AgendaItem.profile_id == profile_id,
            AgendaItem.client_agenda_item_id == payload.client_agenda_item_id,
        )
        .options(joinedload(AgendaItem.task))
    )
    if previous is not None:
        if previous.creation_fingerprint != digest:
            raise ConflictError("client_agenda_item_id was already used with different content")
        return previous, True
    try:
        validate_local_interval(
            payload.scheduled_date, payload.start_time, payload.end_time, payload.time_zone
        )
    except ValueError as error:
        raise AppError(422, "validation_error", "Choose times outside the clock change") from error
    if payload.goal_task_id is not None:
        await available_task(db, profile_id, payload.goal_task_id)
        active = await db.scalar(
            select(AgendaItem.id).where(
                AgendaItem.profile_id == profile_id,
                AgendaItem.goal_task_id == payload.goal_task_id,
                AgendaItem.archived_at.is_(None),
            )
        )
        if active is not None:
            raise ConflictError("The task already has active planning")
    item = AgendaItem(profile_id=profile_id, creation_fingerprint=digest, **payload.model_dump())
    db.add(item)
    await db.commit()
    await db.refresh(item)
    return await owned_item(db, profile_id, item.id), False


async def replace_task_planning(
    db: AsyncSession, profile_id: UUID, item_id: UUID, payload: AgendaReplacement
) -> tuple[AgendaItem, bool]:
    """Archive the old planning and create its replacement in one transaction."""
    original = await owned_item(db, profile_id, item_id, lock=True)
    digest = fingerprint(payload, "client_agenda_item_id", replaces=str(item_id))
    previous = await db.scalar(
        select(AgendaItem)
        .where(
            AgendaItem.profile_id == profile_id,
            AgendaItem.client_agenda_item_id == payload.client_agenda_item_id,
        )
        .options(joinedload(AgendaItem.task))
    )
    if previous is not None:
        if previous.creation_fingerprint != digest:
            raise ConflictError("client_agenda_item_id was already used with different content")
        return previous, True
    actual = original.updated_at
    if actual.tzinfo is None:
        actual = actual.replace(tzinfo=UTC)
    if original.archived_at is not None or actual != payload.expected_updated_at:
        raise ConflictError("The original planning changed; reload before replacing it")
    if (
        original.goal_task_id is None
        or payload.goal_task_id is None
        or original.goal_task_id == payload.goal_task_id
        or payload.source_kind != "goal_task"
    ):
        raise AppError(422, "validation_error", "Choose a different goal task")
    task = await available_task(db, profile_id, payload.goal_task_id)
    goal_completed = await db.scalar(select(Goal.completed_at).where(Goal.id == task.goal_id))
    if task.completed_at is not None or goal_completed is not None:
        raise ConflictError("The target goal or task is completed")
    active = await db.scalar(
        select(AgendaItem.id).where(
            AgendaItem.profile_id == profile_id,
            AgendaItem.goal_task_id == task.id,
            AgendaItem.archived_at.is_(None),
        )
    )
    if active is not None:
        raise ConflictError("The task already has active planning")
    try:
        validate_local_interval(
            payload.scheduled_date, payload.start_time, payload.end_time, payload.time_zone
        )
    except ValueError as error:
        raise AppError(422, "validation_error", "Choose times outside the clock change") from error
    original.archived_at = datetime.now(UTC)
    replacement = AgendaItem(
        profile_id=profile_id,
        creation_fingerprint=digest,
        **payload.model_dump(exclude={"expected_updated_at"}),
    )
    db.add(replacement)
    await db.commit()
    await db.refresh(replacement)
    return await owned_item(db, profile_id, replacement.id), False


async def update_item(
    db: AsyncSession, profile_id: UUID, item_id: UUID, payload: AgendaPatch
) -> AgendaItem:
    item = await owned_item(db, profile_id, item_id, lock=True)
    if item.archived_at is not None:
        raise ConflictError("An archived agenda item cannot be modified")
    task = None
    if item.goal_task_id is not None:
        task = await available_task(db, profile_id, item.goal_task_id)
        if {"label_kind", "label_key"} & payload.model_fields_set:
            raise AppError(422, "validation_error", "Task labels must be changed on the task")
    current = AgendaConfig.model_validate(item)
    completed = task.completed_at if task is not None else item.completed_at
    config = validated_patch(
        AgendaUpdateConfig.model_construct(
            **current.model_dump(), is_completed=completed is not None
        ),
        payload,
    )
    for name, value in config.model_dump(exclude={"is_completed"}).items():
        setattr(item, name, value)
    occurred_at = datetime.now(UTC)
    if task is not None:
        set_completion(db, task, config.is_completed, occurred_at)
    elif config.is_completed != (item.completed_at is not None):
        item.completed_at = occurred_at if config.is_completed else None
    await db.commit()
    return await owned_item(db, profile_id, item_id)


async def archive_item(db: AsyncSession, profile_id: UUID, item_id: UUID) -> None:
    item = await owned_item(db, profile_id, item_id, lock=True)
    if item.archived_at is None:
        item.archived_at = datetime.now(UTC)
    await db.commit()


def items_query(profile_id: UUID) -> Select[tuple[AgendaItem]]:
    return (
        select(AgendaItem)
        .outerjoin(GoalTask, AgendaItem.goal_task_id == GoalTask.id)
        .outerjoin(Goal, GoalTask.goal_id == Goal.id)
        .options(contains_eager(AgendaItem.task))
        .where(
            AgendaItem.profile_id == profile_id,
            AgendaItem.archived_at.is_(None),
            or_(
                AgendaItem.goal_task_id.is_(None),
                (GoalTask.archived_at.is_(None) & Goal.archived_at.is_(None)),
            ),
        )
    )


def completed_expression() -> ColumnElement[datetime | None]:
    return case(
        (AgendaItem.source_kind == "goal_task", GoalTask.completed_at),
        else_=AgendaItem.completed_at,
    )


def ordered_items(query: Select[tuple[AgendaItem]]) -> Select[tuple[AgendaItem]]:
    return query.order_by(
        AgendaItem.scheduled_date,
        AgendaItem.start_time.asc().nulls_last(),
        AgendaItem.position,
        AgendaItem.created_at,
        AgendaItem.id,
    )


def date_range(start: date, end: date) -> list[date]:
    if start > end or (end - start).days >= 31:
        raise AppError(422, "validation_error", "Ranges must contain 1 to 31 ordered local dates")
    return [start + timedelta(days=n) for n in range((end - start).days + 1)]


def week_bounds(day: date) -> tuple[date, date]:
    start = day - timedelta(days=day.weekday())
    # Clamp the final ISO week at Python's supported calendar boundary.
    return start, start + timedelta(days=min(6, (date.max - start).days))


def project_habits(
    habits: list[Habit], completions: dict[UUID, set[date]], day: date
) -> tuple[list[DailyHabit], list[DailyHabit], list[DailyHabit]]:
    scheduled: list[DailyHabit] = []
    unscheduled: list[DailyHabit] = []
    flexible: list[DailyHabit] = []
    week_start, week_end = week_bounds(day)
    for habit in habits:
        if habit.frequency_type == HabitFrequency.SPECIFIC_DAYS and day.isoweekday() not in (
            habit.days_of_week or []
        ):
            continue
        dates = completions.get(habit.id, set())
        projection = DailyHabit(
            **HabitRead.model_validate(habit).model_dump(),
            completed_on_date=day in dates,
            completed_this_week=sum(week_start <= d <= week_end for d in dates),
            target_this_week=habit.target_this_week,
        )
        if habit.scheduled_time is not None:
            scheduled.append(projection)
        elif habit.frequency_type == HabitFrequency.TIMES_PER_WEEK:
            flexible.append(projection)
        else:
            unscheduled.append(projection)
    scheduled.sort(key=lambda h: (h.scheduled_time or time.min, h.created_at, h.id))
    return scheduled, unscheduled, flexible


async def calendar_days(
    db: AsyncSession,
    profile_id: UUID,
    start: date,
    end: date,
    pagination: PaginationParams,
    *,
    only_unscheduled: bool = False,
) -> list[AgendaDay]:
    days = date_range(start, end)
    query = items_query(profile_id).where(AgendaItem.scheduled_date.between(start, end))
    if only_unscheduled:
        query = query.where(AgendaItem.start_time.is_(None))
    items = list(await db.scalars(ordered_items(query)))
    habits = list(
        await db.scalars(
            select(Habit)
            .where(
                Habit.profile_id == profile_id,
                Habit.archived_at.is_(None),
                Habit.is_active.is_(True),
            )
            .order_by(Habit.created_at, Habit.id)
        )
    )
    rows = await db.execute(
        select(HabitCompletion.habit_id, HabitCompletion.completed_on).where(
            HabitCompletion.profile_id == profile_id,
            HabitCompletion.completed_on.between(week_bounds(start)[0], week_bounds(end)[1]),
        )
    )
    completions: dict[UUID, set[date]] = defaultdict(set)
    for habit_id, completed_on in rows:
        completions[habit_id].add(completed_on)
    unplanned = list(
        await db.scalars(
            select(GoalTask)
            .join(Goal, Goal.id == GoalTask.goal_id)
            .where(
                GoalTask.profile_id == profile_id,
                GoalTask.archived_at.is_(None),
                GoalTask.completed_at.is_(None),
                Goal.archived_at.is_(None),
                ~exists().where(
                    AgendaItem.goal_task_id == GoalTask.id, AgendaItem.archived_at.is_(None)
                ),
            )
            .order_by(GoalTask.position, GoalTask.created_at, GoalTask.id)
        )
    )
    by_date: dict[date, list[AgendaRead]] = defaultdict(list)
    for item in items:
        by_date[item.scheduled_date].append(item_read(item))
    result = []
    for day in days:
        scheduled_habits, unscheduled_habits, flexible = project_habits(habits, completions, day)
        sections: dict[str, list[AgendaRead] | list[DailyHabit] | list[TaskRead]] = {
            "scheduled_items": [i for i in by_date[day] if i.start_time is not None],
            "unscheduled_items": [i for i in by_date[day] if i.start_time is None],
            "scheduled_habits": [] if only_unscheduled else scheduled_habits,
            "unscheduled_habits": unscheduled_habits,
            "flexible_habits": flexible,
            "unplanned_tasks": [TaskRead.model_validate(t) for t in unplanned],
        }
        totals = {name: len(values) for name, values in sections.items()}
        page = {
            name: values[pagination.offset : pagination.offset + pagination.limit]
            for name, values in sections.items()
        }
        result.append(
            AgendaDay(
                date=day, totals=totals, limit=pagination.limit, offset=pagination.offset, **page
            )
        )
    return result
