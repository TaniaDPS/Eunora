import hashlib
import json
from datetime import UTC, date, datetime, timedelta
from uuid import UUID
from zoneinfo import ZoneInfo

from pydantic import ValidationError
from sqlalchemy import case, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError, ConflictError, NotFoundError
from app.domain.habits import HabitFrequency
from app.models import Habit, HabitCompletion
from app.schemas.habits import (
    DailyHabit,
    HabitCompletionCreate,
    HabitConfig,
    HabitCreate,
    HabitDailySummary,
    HabitPatch,
    HabitRead,
)
from app.services.goals import available_goal
from app.services.ownership import lock_owner as lock_owner
from app.services.synced_titles import (
    apply_content_changes,
    content_changes,
    present_content,
    require_content_account,
)

HABIT_CONTENT = frozenset({"title", "category"})


async def owned_habit(
    db: AsyncSession, profile_id: UUID, habit_id: UUID, *, lock: bool = False
) -> Habit:
    if lock:
        await lock_owner(db, profile_id)
    query = select(Habit).where(Habit.id == habit_id, Habit.profile_id == profile_id)
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    habit = await db.scalar(query)
    if habit is None:
        raise NotFoundError("Habit")
    return habit


def config_values(config: HabitConfig) -> dict[str, object]:
    data = config.model_dump(include=set(HabitConfig.model_fields))
    days = data.pop("days_of_week")
    data["weekdays_mask"] = sum(1 << (day - 1) for day in days) if days else 0
    return data


async def create_habit(
    db: AsyncSession, profile_id: UUID, payload: HabitCreate
) -> tuple[Habit, bool]:
    original = payload.model_dump(mode="json", exclude={"client_habit_id"})
    # BE-S23 fingerprints predate goal_id. Omitted/null must preserve that canonical payload.
    if original["goal_id"] is None:
        original.pop("goal_id")
    content = present_content(payload, HABIT_CONTENT)
    for field in HABIT_CONTENT - content.keys():
        original.pop(field)
    canonical = json.dumps(
        original,
        sort_keys=True,
        separators=(",", ":"),
    )
    fingerprint = hashlib.sha256(canonical.encode()).hexdigest()
    await lock_owner(db, profile_id)
    if content:
        await require_content_account(db, profile_id)
    previous = await db.scalar(
        select(Habit).where(
            Habit.profile_id == profile_id, Habit.client_habit_id == payload.client_habit_id
        )
    )
    if previous is not None:
        if previous.creation_fingerprint != fingerprint:
            raise ConflictError("client_habit_id was already used with different content")
        return previous, True
    if payload.goal_id is not None:
        await available_goal(db, profile_id, payload.goal_id)
    habit = Habit(
        profile_id=profile_id,
        client_habit_id=payload.client_habit_id,
        creation_fingerprint=fingerprint,
        title=payload.title,
        category=payload.category,
        **config_values(payload),
    )
    db.add(habit)
    await db.flush()
    await db.refresh(habit)
    await db.commit()
    return habit, False


async def update_habit(
    db: AsyncSession, profile_id: UUID, habit_id: UUID, payload: HabitPatch, *, has_if_match: bool
) -> Habit:
    habit = await owned_habit(db, profile_id, habit_id, lock=True)
    if habit.archived_at is not None:
        raise ConflictError("An archived habit cannot be modified")
    current = HabitConfig.model_validate(habit).model_dump()
    current.update(payload.model_dump(exclude_unset=True, include=set(HabitConfig.model_fields)))
    try:
        config = HabitConfig.model_validate(current)
    except ValidationError as exc:
        raise AppError(
            422, "validation_error", "The resulting habit configuration is invalid"
        ) from exc
    if config.goal_id is not None and config.goal_id != habit.goal_id:
        await available_goal(db, profile_id, config.goal_id)
    changes = await content_changes(db, habit, payload, HABIT_CONTENT, has_if_match=has_if_match)
    apply_content_changes(habit, changes)
    if payload.model_fields_set:
        for field, value in config_values(config).items():
            setattr(habit, field, value)
    await db.flush()
    await db.refresh(habit)
    await db.commit()
    return habit


async def archive_habit(db: AsyncSession, profile_id: UUID, habit_id: UUID) -> None:
    habit = await owned_habit(db, profile_id, habit_id, lock=True)
    if habit.archived_at is None:
        habit.archived_at = datetime.now(UTC)
        habit.is_active = False
    await db.commit()


async def complete_habit(
    db: AsyncSession, profile_id: UUID, habit_id: UUID, payload: HabitCompletionCreate
) -> tuple[HabitCompletion, bool]:
    habit = await owned_habit(db, profile_id, habit_id, lock=True)
    existing = await db.scalar(
        select(HabitCompletion).where(
            HabitCompletion.profile_id == profile_id,
            HabitCompletion.client_completion_id == payload.client_completion_id,
        )
    )
    if existing is not None:
        if existing.habit_id != habit_id or existing.completed_on != payload.completed_on:
            raise ConflictError("client_completion_id was already used with different content")
        return existing, True
    if habit.archived_at is not None or not habit.is_active:
        raise ConflictError("New completions require an active, unarchived habit")
    now = datetime.now(UTC)
    if payload.completed_on > now.astimezone(ZoneInfo(habit.time_zone)).date():
        raise AppError(
            422, "validation_error", "completed_on must not be in the habit's local future"
        )
    duplicate = await db.scalar(
        select(HabitCompletion.id).where(
            HabitCompletion.habit_id == habit_id,
            HabitCompletion.completed_on == payload.completed_on,
        )
    )
    if duplicate is not None:
        raise ConflictError("The habit already has a completion for this local date")
    completion = HabitCompletion(
        profile_id=profile_id, habit_id=habit_id, recorded_at=now, **payload.model_dump()
    )
    db.add(completion)
    await db.commit()
    await db.refresh(completion)
    return completion, False


async def uncomplete_habit(
    db: AsyncSession, profile_id: UUID, habit_id: UUID, completed_on: date
) -> None:
    await owned_habit(db, profile_id, habit_id, lock=True)
    completion = await db.scalar(
        select(HabitCompletion).where(
            HabitCompletion.profile_id == profile_id,
            HabitCompletion.habit_id == habit_id,
            HabitCompletion.completed_on == completed_on,
        )
    )
    if completion is not None:
        await db.delete(completion)
    await db.commit()


def completion_range(
    habit: Habit, from_date: date | None, to_date: date | None
) -> tuple[date, date]:
    end = to_date or datetime.now(UTC).astimezone(ZoneInfo(habit.time_zone)).date()
    try:
        start = from_date or end - timedelta(days=89)
    except OverflowError as exc:
        raise AppError(422, "validation_error", "The completion date range is invalid") from exc
    if start > end or (end - start).days > 365:
        raise AppError(
            422, "validation_error", "Date ranges must be ordered and span at most 366 dates"
        )
    return start, end


async def daily_summary(db: AsyncSession, profile_id: UUID, local_date: date) -> HabitDailySummary:
    try:
        week_start = local_date - timedelta(days=local_date.weekday())
        week_end = week_start + timedelta(days=6)
    except OverflowError as exc:
        raise AppError(
            422, "validation_error", "The requested ISO week is outside the date range"
        ) from exc
    habits = list(
        await db.scalars(
            select(Habit)
            .where(
                Habit.profile_id == profile_id,
                Habit.is_active.is_(True),
                Habit.archived_at.is_(None),
            )
            .order_by(Habit.created_at.desc(), Habit.id.desc())
        )
    )
    totals = await db.execute(
        select(
            HabitCompletion.habit_id,
            func.count(HabitCompletion.id),
            func.sum(case((HabitCompletion.completed_on == local_date, 1), else_=0)),
        )
        .where(
            HabitCompletion.profile_id == profile_id,
            HabitCompletion.completed_on >= week_start,
            HabitCompletion.completed_on <= week_end,
        )
        .group_by(HabitCompletion.habit_id)
    )
    counts = {habit_id: (int(weekly), bool(on_date)) for habit_id, weekly, on_date in totals}
    scheduled: list[DailyHabit] = []
    flexible: list[DailyHabit] = []
    for habit in habits:
        is_flexible = habit.frequency_type == HabitFrequency.TIMES_PER_WEEK
        if habit.frequency_type == HabitFrequency.SPECIFIC_DAYS and local_date.isoweekday() not in (
            habit.days_of_week or []
        ):
            continue
        weekly, on_date = counts.get(habit.id, (0, False))
        item = DailyHabit(
            **HabitRead.model_validate(habit).model_dump(),
            completed_on_date=on_date,
            completed_this_week=weekly,
            target_this_week=habit.target_this_week,
        )
        (flexible if is_flexible else scheduled).append(item)
    total = len(scheduled) + len(flexible)
    completed = sum(item.completed_on_date for item in [*scheduled, *flexible])
    # Round to nearest whole percent, with .5 rounded up (no floating point needed).
    percentage = (completed * 200 + total) // (2 * total) if total else 0
    return HabitDailySummary(
        date=local_date,
        total_habits=total,
        completed_habits=completed,
        completion_percentage=percentage,
        scheduled_habits=scheduled,
        flexible_habits=flexible,
    )
