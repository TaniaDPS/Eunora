import hashlib
import json
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError, ConflictError, NotFoundError
from app.domain.enums import DetectionContextType, FocusOutcome
from app.models import AgendaItem, FocusEvent, FocusSession, GoalTask, UsageMetric
from app.schemas.mvp import FocusEventCreate, FocusSessionFinish, FocusSessionRead
from app.services.goals import available_goal
from app.services.ownership import lock_owner

FOCUS_CLOCK_TOLERANCE = timedelta(seconds=2)


def utc(value: datetime) -> datetime:
    return value.replace(tzinfo=UTC) if value.tzinfo is None else value.astimezone(UTC)


async def owned_focus(db: AsyncSession, profile_id: UUID, focus_id: UUID) -> FocusSession:
    focus = await db.scalar(
        select(FocusSession).where(
            FocusSession.id == focus_id, FocusSession.profile_id == profile_id
        )
    )
    if focus is None:
        raise NotFoundError("Focus session")
    return focus


async def validate_focus_source(
    db: AsyncSession, profile_id: UUID, task_id: UUID | None, agenda_id: UUID | None
) -> None:
    if agenda_id is not None:
        item = await db.scalar(
            select(AgendaItem).where(
                AgendaItem.id == agenda_id, AgendaItem.profile_id == profile_id
            )
        )
        if item is None:
            raise NotFoundError("Agenda item")
        if item.archived_at is not None or item.completed_at is not None:
            raise ConflictError("The agenda item is no longer available")
        task_id = item.goal_task_id
    if task_id is not None:
        task = await db.scalar(
            select(GoalTask).where(GoalTask.id == task_id, GoalTask.profile_id == profile_id)
        )
        if task is None:
            raise NotFoundError("Goal task")
        if task.archived_at is not None or task.completed_at is not None:
            raise ConflictError("The goal task is no longer available")
        await available_goal(db, profile_id, task.goal_id)


async def focus_events(db: AsyncSession, profile_id: UUID, focus_id: UUID) -> list[FocusEvent]:
    return list(
        await db.scalars(
            select(FocusEvent)
            .where(FocusEvent.profile_id == profile_id, FocusEvent.focus_session_id == focus_id)
            .order_by(FocusEvent.sequence)
        )
    )


def work_intervals(
    focus: FocusSession, events: list[FocusEvent], as_of: datetime
) -> list[tuple[datetime, datetime]]:
    """Only explicit work intervals count; never infer the prefix of a legacy session."""
    cutoff = utc(as_of)
    if focus.ended_at is not None:
        cutoff = min(cutoff, utc(focus.ended_at))
    result = []
    for index, event in enumerate(events):
        if event.phase_after != "work":
            continue
        start = utc(event.occurred_at)
        end = min(utc(events[index + 1].occurred_at), cutoff) if index + 1 < len(events) else cutoff
        if end > start:
            result.append((start, end))
    return result


async def focus_reads(
    db: AsyncSession, profile_id: UUID, sessions: list[FocusSession]
) -> list[FocusSessionRead]:
    if not sessions:
        return []
    # One query for the entire page, rather than one query per session.
    events = await db.scalars(
        select(FocusEvent)
        .where(
            FocusEvent.profile_id == profile_id,
            FocusEvent.focus_session_id.in_([s.id for s in sessions]),
        )
        .order_by(FocusEvent.focus_session_id, FocusEvent.sequence)
    )
    grouped: dict[UUID, list[FocusEvent]] = {}
    for event in events:
        grouped.setdefault(event.focus_session_id, []).append(event)
    now = datetime.now(UTC)
    results = []
    for focus in sessions:
        timeline = grouped.get(focus.id, [])
        phase = (
            timeline[-1].phase_after
            if timeline
            else ("work" if focus.outcome == FocusOutcome.ACTIVE else "ended")
        )
        effective = None
        if focus.timing_version == "focus-v1" and timeline:
            as_of = utc(focus.ended_at) if focus.ended_at is not None else now
            duration = sum(
                (end - start for start, end in work_intervals(focus, timeline, as_of)), timedelta()
            )
            effective = int(duration.total_seconds())
        results.append(
            FocusSessionRead.model_validate(focus).model_copy(
                update={
                    "phase": phase,
                    "effective_duration_seconds": effective,
                }
            )
        )
    return results


def event_fingerprint(focus_id: UUID, payload: FocusEventCreate | FocusSessionFinish) -> str:
    values = payload.model_dump(mode="json", exclude={"client_event_id", "client_finish_id"})
    # Equal instants with different offsets have the same replay content.
    instant = payload.occurred_at if isinstance(payload, FocusEventCreate) else payload.ended_at
    field = "occurred_at" if isinstance(payload, FocusEventCreate) else "ended_at"
    values[field] = utc(instant).isoformat() if instant is not None else None
    canonical = json.dumps({"focus_session_id": str(focus_id), **values}, sort_keys=True)
    return hashlib.sha256(canonical.encode()).hexdigest()


async def record_focus_event(
    db: AsyncSession,
    profile_id: UUID,
    focus_id: UUID,
    payload: FocusEventCreate | FocusSessionFinish,
) -> tuple[FocusEvent, bool]:
    # All focus, metric and consent writes use the same owner lock, in that order.
    await lock_owner(db, profile_id)
    focus = await owned_focus(db, profile_id, focus_id)
    finishing = isinstance(payload, FocusSessionFinish)
    key = (
        payload.client_finish_id
        if isinstance(payload, FocusSessionFinish)
        else payload.client_event_id
    )
    fingerprint = event_fingerprint(focus_id, payload)
    if key is not None:
        existing = await db.scalar(
            select(FocusEvent).where(
                FocusEvent.profile_id == profile_id, FocusEvent.client_event_id == key
            )
        )
        if existing is not None:
            if existing.focus_session_id != focus_id or existing.payload_fingerprint != fingerprint:
                raise ConflictError("The client event key was already used with different content")
            await db.commit()
            return existing, True
    if focus.outcome != FocusOutcome.ACTIVE:
        raise ConflictError("The focus session has already ended")
    timeline = await focus_events(db, profile_id, focus_id)
    phase = timeline[-1].phase_after if timeline else "work"
    action = payload.outcome.value if isinstance(payload, FocusSessionFinish) else payload.action
    transitions = {
        ("work", "pause"): "paused_work",
        ("rest", "pause"): "paused_rest",
        ("paused_work", "resume"): "work",
        ("paused_rest", "resume"): "rest",
        ("work", "start_rest"): "rest",
        ("rest", "end_rest"): "work",
    }
    next_phase = "ended" if finishing else transitions.get((phase, action))
    if next_phase is None:
        raise ConflictError("The focus event is not valid in the current phase")
    requested = payload.ended_at if isinstance(payload, FocusSessionFinish) else payload.occurred_at
    now = datetime.now(UTC)
    instant = utc(requested) if requested is not None else now
    if instant < utc(focus.started_at) or instant > now + FOCUS_CLOCK_TOLERANCE:
        raise AppError(
            422,
            "validation_error",
            "Event time must be within session start and server clock tolerance",
        )
    # Small device clock skew must not persist a future boundary. Fingerprints
    # still use the original payload so retries preserve their exact identity.
    instant = min(instant, now)
    if timeline and instant < utc(timeline[-1].occurred_at):
        raise ConflictError("Focus events must be submitted in chronological order")
    # A delayed pause must not rewrite work already used to decide an intervention.
    metric_scope = UsageMetric.focus_session_id == focus_id
    if next_phase == "work":
        # A delayed resume/end_rest must not turn accepted everyday capture
        # into focus work retroactively. The shared owner lock serializes both.
        metric_scope = or_(
            metric_scope, UsageMetric.context_type == DetectionContextType.GENERAL_USAGE_V1
        )
    metric_end = await db.scalar(
        select(func.max(UsageMetric.window_end)).where(
            UsageMetric.profile_id == profile_id, metric_scope
        )
    )
    if metric_end is not None and instant < utc(metric_end):
        raise ConflictError("The event predates an already recorded metric window")
    event = FocusEvent(
        profile_id=profile_id,
        focus_session_id=focus_id,
        client_event_id=key or uuid4(),
        sequence=timeline[-1].sequence + 1 if timeline else 1,
        action=action,
        phase_after=next_phase,
        occurred_at=instant,
        received_at=now,
        payload_fingerprint=fingerprint,
    )
    if focus.timing_version is None:
        focus.timing_version = "legacy-partial"
    if isinstance(payload, FocusSessionFinish):
        focus.outcome = payload.outcome
        focus.ended_at = instant
    db.add(event)
    await db.commit()
    await db.refresh(event)
    return event, False
