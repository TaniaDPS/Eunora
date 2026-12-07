"""Session-level rules over persisted usage windows."""

from bisect import bisect_right
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import datetime
from uuid import UUID

from sqlalchemy import and_, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased

from app.core.config import settings
from app.domain.enums import ConsentAction, ConsentType, DetectionContextType
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY, ActivityCategory
from app.ml.accumulated import FOCUS_RULE, RuleEvidence, RuleRow, Window
from app.models import ConsentEvent, Intervention, UsageMetric
from app.schemas.mvp import UsageMetricCreate
from app.services.consents import usage_metrics_notice_versions
from app.services.detection import DetectionResult
from app.services.focus import utc

SESSION_RULES_VERSION = FOCUS_RULE

# Only these declared goals have an explicit divergence policy. A category
# mismatch alone cannot identify distraction for a goal outside this policy.
_FOCUS_DISTRACTIONS = frozenset(
    {
        ActivityCategory.SOCIAL,
        ActivityCategory.VIDEO,
        ActivityCategory.ENTERTAINMENT,
        ActivityCategory.COMMUNICATION,
    }
)
_DISTRACTIONS = {
    ActivityCategory.STUDY: _FOCUS_DISTRACTIONS,
    ActivityCategory.WORK: _FOCUS_DISTRACTIONS,
}


@dataclass(frozen=True, slots=True)
class SessionEvidence:
    session_id: UUID
    active: bool
    in_work_phase: bool
    started_at: datetime
    work_intervals: list[Window]
    intention_start: datetime | None = None
    intention_end: datetime | None = None


@dataclass(slots=True)
class WindowUsage:
    total: int = 0
    off_task: int = 0


def _accepted_windows(groups: dict[Window, WindowUsage]) -> Iterable[Window]:
    """Reject whole connected overlap groups, including nested windows."""
    latest_end: datetime | None = None
    pending: Window | None = None
    for window in sorted(groups):
        start, end = window
        if latest_end is None or start >= latest_end:
            if pending is not None:
                yield pending
            pending = window
            latest_end = end
        else:
            pending = None
            latest_end = max(latest_end, end)
        if groups[window].total > (end - start).total_seconds():
            pending = None
    if pending is not None:
        yield pending


async def _consent_floor(db: AsyncSession, profile_id: UUID, start: datetime) -> datetime:
    grant_event = aliased(ConsentEvent)
    revoked_at = (
        select(func.max(ConsentEvent.occurred_at))
        .where(
            ConsentEvent.profile_id == profile_id,
            ConsentEvent.consent_type == ConsentType.USAGE_METRICS_PROCESSING,
            ConsentEvent.action == ConsentAction.REVOKED,
        )
        .scalar_subquery()
    )
    # After a revocation, even evidence recorded later cannot come from the gap
    # before the next grant of the current notice. An initial grant keeps the
    # existing policy of accepting historical capture with current consent.
    grant = await db.scalar(
        select(func.min(grant_event.occurred_at)).where(
            grant_event.profile_id == profile_id,
            grant_event.consent_type == ConsentType.USAGE_METRICS_PROCESSING,
            grant_event.action == ConsentAction.GRANTED,
            grant_event.notice_version.in_(usage_metrics_notice_versions()),
            grant_event.occurred_at > revoked_at,
        )
    )
    return max(start, utc(grant)) if grant is not None else start


async def _accumulated_seconds(
    db: AsyncSession,
    profile_id: UUID,
    scope: SessionEvidence,
    payload: UsageMetricCreate,
    declared: ActivityCategory,
    distractions: frozenset[ActivityCategory],
) -> tuple[int, RuleEvidence | None]:
    floor = await _consent_floor(
        db, profile_id, max(scope.started_at, scope.intention_start or scope.started_at)
    )
    series = (
        UsageMetric.profile_id == profile_id,
        UsageMetric.focus_session_id == scope.session_id,
        UsageMetric.context_type == DetectionContextType.FOCUS_SESSION,
        UsageMetric.category_taxonomy_version == payload.category_taxonomy_version.value,
    )
    consumed_until = await db.scalar(
        select(func.max(UsageMetric.window_end))
        .join(Intervention, Intervention.usage_metric_id == UsageMetric.id)
        .where(
            *series,
            Intervention.profile_id == profile_id,
            Intervention.reason_code == "category_divergence",
            UsageMetric.window_end > floor,
        )
    )
    if consumed_until is not None:
        floor = max(floor, utc(consumed_until))
    candidate = (utc(payload.window_start), utc(payload.window_end))
    if candidate[0] < floor:
        return 0, None

    # Context validity at ingest is retained by the rule decision for new rows.
    # Earlier rows need a snapshot or a feature-only exclusion as proof.
    valid_at_ingest = or_(
        and_(
            UsageMetric.strategy_version == SESSION_RULES_VERSION,
            UsageMetric.detection_reason != "insufficient_context",
        ),
        UsageMetric.feature_snapshot.is_not(None),
        UsageMetric.feature_exclusion_reason == "invalid_features",
    )
    evidence = select(
        UsageMetric.id,
        UsageMetric.window_start,
        UsageMetric.window_end,
        UsageMetric.observed_category,
        UsageMetric.observed_duration_seconds,
        UsageMetric.opening_count,
    ).where(
        *series,
        UsageMetric.declared_category == declared.value,
        UsageMetric.coverage_complete.is_(True),
        UsageMetric.observed_duration_seconds > 0,
        UsageMetric.window_end > floor,
        UsageMetric.window_start >= floor,
        valid_at_ingest,
    )
    if scope.intention_end is not None:
        evidence = evidence.where(UsageMetric.window_end <= scope.intention_end)

    groups = {
        candidate: WindowUsage(payload.observed_duration_seconds, payload.observed_duration_seconds)
    }
    starts = [start for start, _ in scope.work_intervals]
    rows: list[RuleRow] = [
        (
            None,
            *candidate,
            payload.observed_category.value,
            payload.observed_duration_seconds,
            payload.opening_count,
            True,
        )
    ]
    for metric_id, start, end, category, duration, openings in await db.execute(evidence):
        window = (utc(start), utc(end))
        index = bisect_right(starts, window[0]) - 1
        if index < 0 or window[1] > scope.work_intervals[index][1]:
            continue
        if window[1] > candidate[1]:
            # An older arrival cannot decide while a later window is stored.
            return 0, None
        group = groups.setdefault(window, WindowUsage())
        group.total += duration
        if category in distractions:
            group.off_task += duration
        if settings.ml_shadow_enabled:
            rows.append(
                (metric_id, *window, category, duration, openings, category in distractions)
            )
    accepted = set(_accepted_windows(groups))
    seconds = sum(groups[window].off_task for window in accepted) if candidate in accepted else 0
    threshold = settings.detection_min_off_task_seconds
    if not settings.ml_shadow_enabled or seconds < threshold:
        return seconds, None
    return seconds, RuleEvidence(
        "focus_session",
        declared.value,
        "focus_intention" if scope.intention_start is not None else "focus_session",
        floor,
        candidate[1],
        candidate[1],
        threshold,
        tuple(row for row in rows if (row[1], row[2]) in accepted),
        tuple(scope.work_intervals),
        period_start=scope.started_at,
    )


async def evaluate_session_offtask(
    db: AsyncSession,
    profile_id: UUID,
    scope: SessionEvidence,
    payload: UsageMetricCreate,
    declared: ActivityCategory | None,
    context_valid: bool,
    now: datetime,
) -> DetectionResult:
    distractions = _DISTRACTIONS.get(declared) if declared is not None else None
    seconds = 0
    evidence = None
    if not context_valid or payload.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY:
        reason = "insufficient_context"
    elif payload.observed_category == declared:
        reason = "aligned_category"
    elif (
        declared is None
        or distractions is None
        or payload.observed_category not in distractions
        or payload.coverage_complete is not True
        or not scope.in_work_phase
        or utc(payload.window_end) > now
        or payload.observed_duration_seconds <= 0
    ):
        reason = "session_evidence_ineligible"
    else:
        seconds, evidence = await _accumulated_seconds(
            db, profile_id, scope, payload, declared, distractions
        )
        reason = (
            "category_divergence"
            if seconds >= settings.detection_min_off_task_seconds
            else "category_mismatch_below_threshold"
        )
    decision = reason == "category_divergence"
    return DetectionResult(
        should_intervene=decision,
        score=round(min(seconds / settings.detection_min_off_task_seconds, 1.0), 4),
        reason_code=reason,
        message="¿Quieres volver a tu actividad o continuar de forma intencional?"
        if decision
        else "",
        explanation=(
            "El tiempo observado fuera del objetivo alcanzó el umbral de la sesión."
            if decision
            else "No hay evidencia acumulada elegible para intervenir."
        ),
        strategy_name="rules",
        strategy_version=SESSION_RULES_VERSION,
        evidence=evidence,
    )
