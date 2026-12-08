import asyncio
from collections import defaultdict
from dataclasses import dataclass
from datetime import UTC, date, datetime, time, timedelta
from typing import Literal
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.sql import Select

from app.core.errors import AppError
from app.db.base import utc_now
from app.domain.enums import FocusOutcome
from app.domain.requested_interventions import MANUAL_STRATEGY
from app.models import (
    AnonymousProfile,
    FocusEvent,
    FocusSession,
    Goal,
    HabitCompletion,
    Intervention,
    InterventionResponseEvent,
    UsageMetric,
)
from app.models.exercise_executions import ExerciseExecution
from app.models.progress_events import ProgressEvent
from app.schemas.analytics import AnalyticsBucket, AnalyticsReport
from app.services.focus import utc, work_intervals

MAX_ROWS = 20_000
Interval = tuple[datetime, datetime]


def union_seconds(intervals: list[Interval], start: datetime, end: datetime) -> int:
    pieces = sorted((max(start, a), min(end, b)) for a, b in intervals if a < end and b > start)
    total = timedelta()
    cursor = start
    for a, b in pieces:
        if b > max(cursor, a):
            total += b - max(cursor, a)
        cursor = max(cursor, b)
    return int(total.total_seconds())


@dataclass
class UsageWindow:
    start: datetime
    end: datetime
    categories: dict[str, int]
    complete: bool
    ambiguous: bool = False


def usage_windows(metrics: list[UsageMetric]) -> list[UsageWindow]:
    grouped: dict[Interval, list[UsageMetric]] = defaultdict(list)
    for metric in metrics:
        grouped[(utc(metric.window_start), utc(metric.window_end))].append(metric)
    result = []
    for (start, end), records in sorted(grouped.items()):
        categories: dict[str, int] = {}
        ambiguous = end <= start
        for record in records:
            old = categories.get(record.observed_category)
            if old is not None and old != record.observed_duration_seconds:
                ambiguous = True
            categories[record.observed_category] = record.observed_duration_seconds
        ambiguous |= sum(categories.values()) > (end - start).total_seconds()
        result.append(
            UsageWindow(
                start,
                end,
                categories,
                all(record.coverage_complete is True for record in records),
                ambiguous,
            )
        )
    # Different contexts do not make overlapping observations independent time.
    furthest: UsageWindow | None = None
    for window in result:
        if furthest is not None and window.start < furthest.end:
            furthest.ambiguous = window.ambiguous = True
        if furthest is None or window.end > furthest.end:
            furthest = window
    return result


@dataclass
class Sources:
    usage: list[UsageWindow]
    focuses: list[FocusSession]
    focus_work: list[Interval]
    pauses: list[ExerciseExecution]
    interventions: list[Intervention]
    responses: list[tuple[InterventionResponseEvent, str]]
    habits: list[HabitCompletion]
    progress: list[ProgressEvent]
    goals: list[Goal]
    known_focus_ids: set[UUID]


def bucket(
    data: Sources,
    start: datetime,
    end: datetime,
    label: str,
    *,
    habit_dates: tuple[date, date] | None = None,
) -> AnalyticsBucket:
    result = AnalyticsBucket(start=start, end=end, label=label)
    windows = [w for w in data.usage if w.start < end and w.end > start]
    contained = [w for w in windows if not w.ambiguous and start <= w.start and w.end <= end]
    result.usage_windows = len(windows)
    result.usage_excluded_windows = sum(w.ambiguous for w in windows)
    result.usage_boundary_windows = sum(w.start < start or w.end > end for w in windows)
    result.usage_partial_windows = sum(not w.complete for w in windows)
    coverage = [(w.start, w.end) for w in windows if not w.ambiguous]
    result.usage_coverage_seconds = union_seconds(coverage, start, end)
    result.usage_complete_coverage_seconds = union_seconds(
        [(w.start, w.end) for w in windows if not w.ambiguous and w.complete], start, end
    )
    if contained:
        result.usage_seconds = sum(sum(w.categories.values()) for w in contained)
        for window in contained:
            for category, seconds in window.categories.items():
                result.usage_by_category[category] = (
                    result.usage_by_category.get(category, 0) + seconds
                )
    focuses = [
        f
        for f in data.focuses
        if utc(f.started_at) < end and (f.ended_at is None or utc(f.ended_at) > start)
    ]
    result.focus_unknown_sessions = sum(f.id not in data.known_focus_ids for f in focuses)
    if any(f.id in data.known_focus_ids for f in focuses):
        result.focus_effective_seconds = union_seconds(data.focus_work, start, end)
    result.focus_completed = sum(
        f.outcome == FocusOutcome.COMPLETED
        and f.ended_at is not None
        and start <= utc(f.ended_at) < end
        for f in data.focuses
    )
    finished = [p for p in data.pauses if p.ended_at is not None and start <= utc(p.ended_at) < end]
    result.pauses_completed = sum(p.status == "completed" for p in finished)
    result.pauses_abandoned = sum(p.status == "abandoned" for p in finished)
    result.pause_unknown_executions = sum(p.effective_seconds is None for p in finished)
    durations = [
        p for p in finished if utc(p.started_at) >= start and p.effective_seconds is not None
    ]
    if durations:
        result.pause_effective_seconds = sum(p.effective_seconds or 0 for p in durations)
    result.pause_boundary_executions = sum(utc(p.started_at) < start for p in finished)
    for intervention in data.interventions:
        if start <= utc(intervention.generated_at) < end:
            if intervention.strategy_name == MANUAL_STRATEGY:
                result.interventions_requested += 1
            else:
                result.interventions_generated += 1
    for response, strategy in data.responses:
        if start <= utc(response.responded_at) < end:
            action = response.action.value
            counts = (
                result.requested_intervention_responses
                if strategy == MANUAL_STRATEGY
                else result.intervention_responses
            )
            counts[action] = counts.get(action, 0) + 1
    if habit_dates is not None:
        result.habits_completed = sum(
            habit_dates[0] <= h.completed_on <= habit_dates[1] for h in data.habits
        )
    for event in data.progress:
        if start <= utc(event.occurred_at) < end:
            name = ("goals" if event.task_id is None else "tasks") + (
                "_completed_events" if event.is_completed else "_reopened_events"
            )
            setattr(result, name, getattr(result, name) + 1)
    return result


def change(current: int | None, previous: int | None) -> float | None:
    return (
        round((current - previous) * 100 / previous, 2)
        if current is not None and previous
        else None
    )


def render(
    data: Sources, profile: AnonymousProfile, first: date, last: date, zone: ZoneInfo, now: datetime
) -> AnalyticsReport:
    start = datetime.combine(first, time(), zone).astimezone(UTC)
    end = min(now, datetime.combine(last + timedelta(days=1), time(), zone).astimezone(UTC))
    previous_start = start - (end - start)
    period = bucket(data, start, end, "selected", habit_dates=(first, last))
    comparison = bucket(data, previous_start, start, "preceding_equal_elapsed_time")
    daily = []
    hourly = []
    day = first
    while day <= last:
        a = datetime.combine(day, time(), zone).astimezone(UTC)
        b = min(end, datetime.combine(day + timedelta(days=1), time(), zone).astimezone(UTC))
        daily.append(bucket(data, a, b, day.isoformat(), habit_dates=(day, day)))
        cursor = a
        while cursor < b:
            next_hour = min(cursor + timedelta(hours=1), b)
            hourly.append(bucket(data, cursor, next_hour, cursor.astimezone(zone).isoformat()))
            cursor = next_hour
        day += timedelta(days=1)
    elapsed = int((end - start).total_seconds())
    usage_change = None
    if elapsed > 0 and all(
        b.usage_complete_coverage_seconds == elapsed
        and b.usage_excluded_windows == 0
        and b.usage_boundary_windows == 0
        for b in (period, comparison)
    ):
        usage_change = change(period.usage_seconds, comparison.usage_seconds)
    goals = [g for g in data.goals if g.archived_at is None]
    return AnalyticsReport(
        start_date=first,
        end_date=last,
        time_zone=zone.key,
        generated_at=now,
        period=period,
        comparison=comparison,
        daily=daily,
        hourly=hourly,
        usage_change_percent=usage_change,
        focus_change_percent=(
            change(period.focus_effective_seconds, comparison.focus_effective_seconds)
            if not period.focus_unknown_sessions and not comparison.focus_unknown_sessions
            else None
        ),
        goals_current=len(goals),
        goals_completed_current=sum(g.completed_at is not None for g in goals),
        goals_completed_in_period_current=sum(
            g.completed_at is not None and start <= utc(g.completed_at) < end for g in goals
        ),
        profile_created_at=profile.created_at,
        days_since_profile_creation=max(
            1,
            (now.astimezone(zone).date() - utc(profile.created_at).astimezone(zone).date()).days
            + 1,
        ),
    )


async def rows[RowT](db: AsyncSession, statement: Select[tuple[RowT]]) -> list[RowT]:
    result = list(await db.scalars(statement.limit(MAX_ROWS + 1)))
    if len(result) > MAX_ROWS:
        raise AppError(422, "analytics_volume_limit", "Narrow the analytics date range")
    return result


async def report(
    db: AsyncSession,
    profile: AnonymousProfile,
    first: date | None,
    last: date | None,
    time_zone: str,
    period: Literal["today", "week", "month", "last_31_days"] = "week",
) -> AnalyticsReport:
    try:
        zone = ZoneInfo(time_zone)
    except (ValueError, ZoneInfoNotFoundError):
        raise AppError(422, "invalid_time_zone", "Expected an IANA time zone") from None
    now = utc_now()
    today = now.astimezone(zone).date()
    last = last or today
    first = (
        first
        or {
            "today": last,
            "week": last - timedelta(days=last.weekday()),
            "month": last.replace(day=1),
            "last_31_days": last - timedelta(days=30),
        }[period]
    )
    if last < first or (last - first).days >= 31 or last > today:
        raise AppError(422, "invalid_range", "Expected 1 to 31 local dates, not in the future")
    start = datetime.combine(first, time(), zone).astimezone(UTC)
    end = min(now, datetime.combine(last + timedelta(days=1), time(), zone).astimezone(UTC))
    lower = start - (end - start)
    owner = profile.id
    metrics = await rows(
        db,
        select(UsageMetric).where(
            UsageMetric.profile_id == owner,
            UsageMetric.window_start < end,
            UsageMetric.window_end > lower,
        ),
    )
    focuses = await rows(
        db,
        select(FocusSession).where(
            FocusSession.profile_id == owner,
            FocusSession.started_at < end,
            or_(FocusSession.ended_at.is_(None), FocusSession.ended_at >= lower),
        ),
    )
    events = (
        await rows(
            db,
            select(FocusEvent)
            .where(
                FocusEvent.profile_id == owner,
                FocusEvent.focus_session_id.in_([f.id for f in focuses]),
            )
            .order_by(FocusEvent.sequence),
        )
        if focuses
        else []
    )
    timelines: dict[UUID, list[FocusEvent]] = defaultdict(list)
    for event in events:
        timelines[event.focus_session_id].append(event)
    intervals = [
        piece
        for focus in focuses
        if focus.timing_version == "focus-v1"
        for piece in work_intervals(focus, timelines[focus.id], end)
    ]
    pauses = await rows(
        db,
        select(ExerciseExecution).where(
            ExerciseExecution.profile_id == owner,
            ExerciseExecution.ended_at >= lower,
            ExerciseExecution.ended_at < end,
        ),
    )
    interventions = await rows(
        db,
        select(Intervention).where(
            Intervention.profile_id == owner,
            Intervention.generated_at >= lower,
            Intervention.generated_at < end,
        ),
    )
    # Responses can belong to interventions generated before the report range.
    # Resolve the original strategy by ID and owner, independently of generated_at.
    responses = list(
        (
            await db.execute(
                select(InterventionResponseEvent, Intervention.strategy_name)
                .join(
                    Intervention,
                    (Intervention.id == InterventionResponseEvent.intervention_id)
                    & (Intervention.profile_id == InterventionResponseEvent.profile_id),
                )
                .where(
                    InterventionResponseEvent.profile_id == owner,
                    InterventionResponseEvent.responded_at >= lower,
                    InterventionResponseEvent.responded_at < end,
                )
                .limit(MAX_ROWS + 1)
            )
        ).tuples()
    )
    if len(responses) > MAX_ROWS:
        raise AppError(422, "analytics_volume_limit", "Narrow the analytics date range")
    habits = await rows(
        db,
        select(HabitCompletion).where(
            HabitCompletion.profile_id == owner,
            HabitCompletion.completed_on >= lower.astimezone(zone).date(),
            HabitCompletion.completed_on <= last,
        ),
    )
    progress = await rows(
        db,
        select(ProgressEvent).where(
            ProgressEvent.profile_id == owner,
            ProgressEvent.occurred_at >= lower,
            ProgressEvent.occurred_at < end,
        ),
    )
    goals = await rows(db, select(Goal).where(Goal.profile_id == owner))
    data = Sources(
        usage_windows(metrics),
        focuses,
        intervals,
        pauses,
        interventions,
        responses,
        habits,
        progress,
        goals,
        {f.id for f in focuses if f.timing_version == "focus-v1" and timelines[f.id]},
    )
    return await asyncio.to_thread(render, data, profile, first, last, zone, now)
