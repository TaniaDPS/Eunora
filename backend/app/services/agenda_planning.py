import hashlib
import hmac
import json
from dataclasses import dataclass
from datetime import UTC, date, datetime, time, timedelta
from typing import Any
from uuid import UUID
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import joinedload

from app.core.config import settings
from app.core.errors import AppError, ConflictError, NotFoundError
from app.db.base import utc_now
from app.domain.agenda_planning import Interval, conflicts, local_time, overlaps, recommend, ticks
from app.domain.habits import HabitFrequency
from app.models import AgendaItem, AgendaReplanApplication, Habit, HabitCompletion
from app.schemas.agenda import validate_local_interval
from app.schemas.agenda_planning import (
    ConflictRead,
    PlanningConflict,
    PlanningRequest,
    PreviewRead,
    ReplanApply,
    ReplanProposal,
    ScheduleMove,
)
from app.schemas.habits import HabitRead
from app.services.agenda import item_read, items_query
from app.services.goals import fingerprint
from app.services.ownership import lock_owner

MAX_ITEMS = 500
MAX_HABITS = 100
MAX_CONFLICTS = 1000
PREVIEW_LIFETIME = timedelta(minutes=15)

# Keep the pre-BE-15 signature shape, including the nested task, as the API evolves.
ITEM_SNAPSHOT_FIELDS: dict[str, Any] = dict.fromkeys(
    (
        "source_kind goal_task_id label_kind label_key scheduled_date start_time end_time "
        "time_zone position id client_agenda_item_id completed_at archived_at created_at updated_at"
    ).split(),
    True,
)
ITEM_SNAPSHOT_FIELDS["task"] = set(
    (
        "label_kind label_key position id client_task_id goal_id "
        "completed_at archived_at created_at updated_at"
    ).split()
)
HABIT_SNAPSHOT_FIELDS = set(
    (
        "label_kind label_key goal_id frequency_type days_of_week times_per_week scheduled_time "
        "time_zone is_active id client_habit_id archived_at created_at updated_at"
    ).split()
)


@dataclass
class PlanningContext:
    items: list[AgendaItem]
    habits: list[Habit]
    completed_habits: list[UUID]

    def snapshot(self) -> dict[str, object]:
        return {
            "items": [
                item_read(item).model_dump(include=ITEM_SNAPSHOT_FIELDS) for item in self.items
            ],
            "habits": [
                HabitRead.model_validate(h).model_dump(include=HABIT_SNAPSHOT_FIELDS)
                for h in self.habits
            ],
            "completed_habits": self.completed_habits,
        }


async def load_context(
    db: AsyncSession, profile_id: UUID, day: date, zone: str, *, lock: bool = False
) -> PlanningContext:
    query = (
        items_query(profile_id)
        .where(
            AgendaItem.scheduled_date == day,
            AgendaItem.time_zone == zone,
        )
        .order_by(AgendaItem.id)
        .limit(MAX_ITEMS + 1)
        .execution_options(populate_existing=True)
    )
    if lock:
        query = query.with_for_update(of=AgendaItem)
    items = list(await db.scalars(query))
    habits = list(
        await db.scalars(
            select(Habit)
            .where(
                Habit.profile_id == profile_id,
                Habit.archived_at.is_(None),
                Habit.is_active.is_(True),
                Habit.time_zone == zone,
            )
            .order_by(Habit.id)
            .limit(MAX_HABITS + 1)
            .execution_options(populate_existing=True)
        )
    )
    if len(items) > MAX_ITEMS or len(habits) > MAX_HABITS:
        raise AppError(422, "validation_error", "The planning context exceeds supported limits")
    habits = [
        h
        for h in habits
        if h.frequency_type != HabitFrequency.SPECIFIC_DAYS
        or day.isoweekday() in (h.days_of_week or [])
    ]
    completed = list(
        await db.scalars(
            select(HabitCompletion.habit_id)
            .where(
                HabitCompletion.profile_id == profile_id,
                HabitCompletion.completed_on == day,
            )
            .order_by(HabitCompletion.habit_id)
        )
    )
    return PlanningContext(items, habits, completed)


def item_intervals(context: PlanningContext) -> list[Interval]:
    return [
        Interval("agenda_item", i.id, ticks(i.start_time), ticks(i.end_time))
        for i in context.items
        if i.start_time is not None and i.end_time is not None
    ]


def conflict_reads(intervals: list[Interval]) -> list[PlanningConflict]:
    pairs = conflicts(intervals)
    if len(pairs) > MAX_CONFLICTS:
        raise AppError(422, "validation_error", "Too many conflicts to plan safely")
    return [
        PlanningConflict(
            first_kind=a.kind,
            first_id=a.id,
            second_kind=b.kind,
            second_id=b.id,
            start_time=local_time(max(a.start, b.start)),
            end_time=local_time(min(a.end, b.end)),
        )
        for a, b in pairs
    ]


async def detect_conflicts(
    db: AsyncSession, profile_id: UUID, day: date, zone: str
) -> ConflictRead:
    await lock_owner(db, profile_id)
    context = await load_context(db, profile_id, day, zone)
    return ConflictRead(
        date=day,
        time_zone=zone,
        conflicts=conflict_reads(item_intervals(context)),
        unresolved_habit_ids=[h.id for h in context.habits if h.scheduled_time is not None],
    )


async def selected_items(
    db: AsyncSession,
    profile_id: UUID,
    request: PlanningRequest,
    context: PlanningContext,
    now: datetime,
) -> list[AgendaItem]:
    # Batched ownership lookup also covers own rows outside this date/zone and archived rows.
    found = list(
        await db.scalars(
            select(AgendaItem)
            .where(
                AgendaItem.profile_id == profile_id,
                AgendaItem.id.in_(request.movable_item_ids),
            )
            .options(joinedload(AgendaItem.task))
            .execution_options(populate_existing=True)
        )
    )
    if len(found) != len(request.movable_item_ids):
        raise NotFoundError("Agenda item")
    visible = {i.id for i in context.items}
    local_now = now.astimezone(ZoneInfo(request.time_zone)).replace(tzinfo=None)
    for item in found:
        if item.id not in visible or item.start_time is None or item.end_time is None:
            raise ConflictError("Only active scheduled items in this date and zone can be moved")
        if (
            item_read(item).completed_at is not None
            or datetime.combine(item.scheduled_date, item.start_time) <= local_now
        ):
            raise ConflictError("Completed or already started activities cannot be replanned")
    return found


def habit_intervals(
    context: PlanningContext, request: PlanningRequest
) -> tuple[list[Interval], list[UUID]]:
    scheduled = {h.id: h for h in context.habits if h.scheduled_time is not None}
    provided = {b.habit_id: b.end_time for b in request.habit_blocks}
    if not provided.keys() <= scheduled.keys():
        raise NotFoundError("Scheduled habit")
    result = []
    for habit_id, end in provided.items():
        start = scheduled[habit_id].scheduled_time
        assert start is not None
        if end <= start:
            raise AppError(
                422, "validation_error", "Habit blocks must end after their scheduled time"
            )
        result.append(Interval("habit", habit_id, ticks(start), ticks(end)))
    # A habit before the window could extend into it; without duration we cannot assume otherwise.
    unresolved = [
        h.id
        for h in scheduled.values()
        if h.id not in provided
        and h.scheduled_time is not None
        and h.scheduled_time < request.window_end
    ]
    return result, unresolved


def validate_context_times(context: PlanningContext, request: PlanningRequest) -> None:
    try:
        validate_local_interval(
            request.date, request.window_start, request.window_end, request.time_zone
        )
        for item in context.items:
            validate_local_interval(request.date, item.start_time, item.end_time, request.time_zone)
        ends = {block.habit_id: block.end_time for block in request.habit_blocks}
        for habit in context.habits:
            if habit.id in ends:
                validate_local_interval(
                    request.date, habit.scheduled_time, ends[habit.id], request.time_zone
                )
    except ValueError as error:
        raise AppError(422, "validation_error", "Choose times outside the clock change") from error


def json_value(value: object) -> str:
    if isinstance(value, datetime):
        return value.replace(tzinfo=value.tzinfo or UTC).astimezone(UTC).isoformat()
    if isinstance(value, date | time):
        return value.isoformat()
    if isinstance(value, UUID):
        return str(value)
    raise TypeError("Unsupported planning state")


def preview_signature(profile_id: UUID, proposal: ReplanProposal, context: PlanningContext) -> str:
    canonical = json.dumps(
        {"proposal": proposal.model_dump(exclude={"preview_token"}), "state": context.snapshot()},
        default=json_value,
        sort_keys=True,
        separators=(",", ":"),
    )
    return hmac.new(
        settings.rate_limit_secret.get_secret_value().encode(),
        f"agenda-preview-v1:{profile_id}:{canonical}".encode(),
        hashlib.sha256,
    ).hexdigest()


def future_start(request: PlanningRequest, now: datetime) -> int:
    local_now = now.astimezone(ZoneInfo(request.time_zone))
    if request.date < local_now.date():
        raise ConflictError("Past dates cannot be replanned")
    return ticks(local_now.time()) + 1 if request.date == local_now.date() else 0


async def preview(db: AsyncSession, profile_id: UUID, request: PlanningRequest) -> PreviewRead:
    await lock_owner(db, profile_id)
    context = await load_context(db, profile_id, request.date, request.time_zone)
    validate_context_times(context, request)
    now = utc_now()
    selected = await selected_items(db, profile_id, request, context, now)
    lower = future_start(request, now)
    intervals = item_intervals(context)
    habits, unresolved = habit_intervals(context, request)
    original_conflicts = conflict_reads([*intervals, *habits])
    proposals = []
    fixed_conflicts = False
    if not unresolved:
        movable_ids = {i.id for i in selected}
        movable = [i for i in intervals if i.id in movable_ids]
        fixed = [i for i in intervals if i.id not in movable_ids] + habits
        fixed_conflicts = any(
            max(a.start, b.start) < ticks(request.window_end)
            and min(a.end, b.end) > max(lower, ticks(request.window_start))
            for a, b in conflicts(fixed)
        )
        alternatives = (
            []
            if fixed_conflicts
            else recommend(
                movable,
                fixed,
                ticks(request.window_start),
                ticks(request.window_end),
                lower,
                {c.agenda_item_id: ticks(c.start_time) for c in request.preferred_starts},
                request.slot_step_minutes * 60 * 1_000_000,
                request.max_proposals,
            )
        )
        by_id = {i.id: i for i in movable}
        for placements in alternatives:
            moves = [
                ScheduleMove(
                    agenda_item_id=p.id,
                    scheduled_date=request.date,
                    time_zone=request.time_zone,
                    previous_start_time=local_time(by_id[p.id].start),
                    previous_end_time=local_time(by_id[p.id].end),
                    start_time=local_time(p.start),
                    end_time=local_time(p.end),
                )
                for p in placements
            ]
            proposal = ReplanProposal(
                context=request,
                moves=moves,
                issued_at=now,
                expires_at=now + PREVIEW_LIFETIME,
                preview_token="0" * 64,
            )
            try:
                for move in moves:
                    validate_local_interval(
                        request.date, move.start_time, move.end_time, request.time_zone
                    )
            except ValueError:
                continue
            proposal.preview_token = preview_signature(profile_id, proposal, context)
            proposals.append(proposal)
    return PreviewRead(
        date=request.date,
        time_zone=request.time_zone,
        conflicts=original_conflicts,
        unresolved_habit_ids=unresolved,
        status="ready" if proposals else "unavailable",
        reason=None
        if proposals
        else (
            "habit_duration_required"
            if unresolved
            else "fixed_conflicts"
            if fixed_conflicts
            else "no_available_schedule"
        ),
        proposals=proposals,
    )


def validate_moves(proposal: ReplanProposal, context: PlanningContext, lower: int) -> None:
    request = proposal.context
    by_id = {i.id: i for i in item_intervals(context)}
    ids = [m.agenda_item_id for m in proposal.moves]
    if len(set(ids)) != len(ids) or set(ids) != set(request.movable_item_ids):
        raise ConflictError("The proposal cannot be applied")
    occupied = [i for i in by_id.values() if i.id not in ids]
    habits, unresolved = habit_intervals(context, request)
    if unresolved:
        raise ConflictError("The proposal cannot be applied")
    occupied.extend(habits)
    for move in proposal.moves:
        original = by_id[move.agenda_item_id]
        placed = Interval(
            "agenda_item", move.agenda_item_id, ticks(move.start_time), ticks(move.end_time)
        )
        if (
            move.scheduled_date != request.date
            or move.time_zone != request.time_zone
            or ticks(move.previous_start_time) != original.start
            or ticks(move.previous_end_time) != original.end
            or placed.end - placed.start != original.end - original.start
            or placed.start
            < max(
                lower,
                ticks(request.window_start),
                0
                if any(c.agenda_item_id == move.agenda_item_id for c in request.preferred_starts)
                else original.start,
            )
            or placed.end > ticks(request.window_end)
            or any(overlaps(placed, block) for block in occupied)
        ):
            raise ConflictError("The proposal cannot be applied")
        occupied.append(placed)


async def apply(
    db: AsyncSession, profile_id: UUID, payload: ReplanApply
) -> tuple[AgendaReplanApplication, bool]:
    await lock_owner(db, profile_id)
    digest = fingerprint(payload, "client_application_id")
    previous = await db.scalar(
        select(AgendaReplanApplication).where(
            AgendaReplanApplication.profile_id == profile_id,
            AgendaReplanApplication.client_application_id == payload.client_application_id,
        )
    )
    if previous is not None:
        if previous.creation_fingerprint != digest:
            raise ConflictError("client_application_id was already used with different content")
        return previous, True
    proposal = payload.proposal
    request = proposal.context
    context = await load_context(db, profile_id, request.date, request.time_zone, lock=True)
    validate_context_times(context, request)
    now = utc_now()
    selected = await selected_items(db, profile_id, request, context, now)
    if not hmac.compare_digest(
        proposal.preview_token, preview_signature(profile_id, proposal, context)
    ):
        raise ConflictError("The proposal is stale or invalid; request a new preview")
    if now >= proposal.expires_at:
        raise ConflictError("The proposal has expired; request a new preview")
    validate_moves(proposal, context, future_start(request, now))
    by_id = {i.id: i for i in selected}
    # No planner call here: write only the exact signed moves after all checks pass.
    for move in proposal.moves:
        item = by_id[move.agenda_item_id]
        item.start_time = move.start_time
        item.end_time = move.end_time
    await db.flush()
    receipt = AgendaReplanApplication(
        profile_id=profile_id,
        client_application_id=payload.client_application_id,
        creation_fingerprint=digest,
        changes=[m.model_dump(mode="json") for m in proposal.moves],
    )
    db.add(receipt)
    await db.commit()
    await db.refresh(receipt)
    return receipt, False
