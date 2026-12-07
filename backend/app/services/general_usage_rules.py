"""Versioned lower-bound rules for authorized everyday capture, independent of ML.

All decision reads/writes run under the existing owner lock in metrics.py.
Periods and evidence are UTC half-open intervals; no aggregate is prorated.
"""

from dataclasses import dataclass
from datetime import UTC, datetime, time, timedelta
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from sqlalchemy import false, or_, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.sql.elements import ColumnElement

from app.core.config import settings
from app.domain.enums import (
    ConsentAction,
    ConsentType,
    DetectionContextType,
    FocusOutcome,
    GuidingIntentionArea,
)
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY, ActivityCategory
from app.ml.accumulated import GENERAL_RULE, RuleEvidence, RuleRow
from app.models import (
    ConsentEvent,
    FocusSession,
    GuidingIntention,
    Intervention,
    InterventionPreference,
    UsageMetric,
)
from app.schemas.mvp import UsageMetricCreate
from app.services.detection import DetectionResult
from app.services.focus import focus_events, utc

GENERAL_RULES_VERSION = GENERAL_RULE
RECREATIONAL_REASON = "recreational_daily_limit_reached"
REST_REASON = "rest_usage_minimum_reached"
RECREATIONAL_CATEGORIES = frozenset({"social", "video", "entertainment"})
REST_CATEGORIES = frozenset(category.value for category in ActivityCategory) - {"unknown"}


@dataclass(frozen=True, slots=True)
class RulePeriod:
    start: datetime
    end: datetime
    threshold: int
    reason: str
    categories: frozenset[str]


def _boundary(
    local: datetime, zone: ZoneInfo, *, start: bool, civil_day: bool = False
) -> datetime | None:
    candidates = {local.replace(tzinfo=zone, fold=fold).astimezone(UTC) for fold in (0, 1)}
    valid = sorted(
        candidate
        for candidate in candidates
        if candidate.astimezone(zone).replace(tzinfo=None) == local
    )
    if valid:
        # A rest interval starts at the later fold and ends at the earlier fold.
        # Civil days instead share the earliest boundary with the following day.
        return valid[0] if civil_day or not start else valid[-1]
    if civil_day:
        # Midnight gaps (e.g. Santiago) begin at the first real instant after midnight.
        later = [c for c in candidates if c.astimezone(zone).replace(tzinfo=None) > local]
        return min(later) if later else None
    # A nonexistent configured rest endpoint cannot supply reliable boundaries.
    return None


def rule_period(
    now: datetime, preference: InterventionPreference, area: GuidingIntentionArea
) -> RulePeriod | None:
    try:
        zone = ZoneInfo(preference.time_zone)
    except (ZoneInfoNotFoundError, ValueError, TypeError):
        return None
    local = now.astimezone(zone)
    if area == GuidingIntentionArea.SOCIAL_MEDIA:
        threshold = preference.recreational_daily_limit_seconds
        if threshold is None or not 1 <= threshold <= 86400:
            return None
        midnight = datetime.combine(local.date(), time.min)
        start = _boundary(midnight, zone, start=True, civil_day=True)
        end = _boundary(midnight + timedelta(days=1), zone, start=False, civil_day=True)
        reason, categories = RECREATIONAL_REASON, RECREATIONAL_CATEGORIES
    elif area == GuidingIntentionArea.REST:
        threshold = preference.rest_minimum_usage_seconds
        begin, finish = preference.rest_start, preference.rest_end
        if (
            begin is None
            or finish is None
            or begin == finish
            or begin.tzinfo is not None
            or finish.tzinfo is not None
            or threshold is None
            or not 1 <= threshold <= 86400
        ):
            return None
        day = local.date()
        wall = local.time().replace(tzinfo=None)
        if begin > finish and wall < finish:
            day -= timedelta(days=1)
        start = _boundary(datetime.combine(day, begin), zone, start=True)
        end = _boundary(
            datetime.combine(day + timedelta(days=int(begin > finish)), finish),
            zone,
            start=False,
        )
        reason, categories = REST_REASON, REST_CATEGORIES
    else:
        return None
    if start is None or end is None or not start <= now < end:
        return None
    return RulePeriod(start, end, threshold, reason, categories)


async def authorization_floor(db: AsyncSession, profile_id: UUID) -> datetime | None:
    """First grant of the current uninterrupted expanded authorization epoch."""
    events = await db.scalars(
        select(ConsentEvent)
        .where(
            ConsentEvent.profile_id == profile_id,
            ConsentEvent.consent_type == ConsentType.USAGE_METRICS_PROCESSING,
        )
        .order_by(ConsentEvent.occurred_at, ConsentEvent.id)
    )
    floor = None
    for event in events:
        if (
            event.action != ConsentAction.GRANTED
            or event.notice_version != settings.usage_metrics_general_notice_version
        ):
            floor = None
        elif floor is None:
            floor = utc(event.occurred_at)
    return floor


async def _scope(
    db: AsyncSession, profile_id: UUID, preference: InterventionPreference | None, now: datetime
) -> tuple[GuidingIntention, RulePeriod, datetime] | None:
    if (
        not settings.general_usage_capture_enabled
        or preference is None
        or preference.general_rules_valid_from is None
    ):
        return None
    active_sessions = await db.scalars(
        select(FocusSession).where(
            FocusSession.profile_id == profile_id,
            FocusSession.outcome == FocusOutcome.ACTIVE,
            FocusSession.ended_at.is_(None),
            FocusSession.started_at <= now,
        )
    )
    for session in active_sessions:
        timeline = await focus_events(db, profile_id, session.id)
        if (
            session.timing_version != "focus-v1"
            or not timeline
            or timeline[-1].phase_after == "work"
        ):
            return None
    guiding = await db.scalar(
        select(GuidingIntention).where(
            GuidingIntention.profile_id == profile_id,
            GuidingIntention.ended_at.is_(None),
            GuidingIntention.started_at <= now,
        )
    )
    if guiding is None:
        return None
    period = rule_period(now, preference, guiding.area)
    if period is None:
        return None
    authorized = await authorization_floor(db, profile_id)
    if authorized is None:
        return None
    floor = max(
        period.start, authorized, utc(guiding.started_at), utc(preference.general_rules_valid_from)
    )
    return guiding, period, floor


def _evidence_conditions(
    profile_id: UUID, guiding_id: UUID, period: RulePeriod, floor: datetime, now: datetime
) -> tuple[ColumnElement[bool], ...]:
    return (
        UsageMetric.profile_id == profile_id,
        UsageMetric.context_type == DetectionContextType.GENERAL_USAGE_V1,
        UsageMetric.guiding_intention_id == guiding_id,
        UsageMetric.coverage_complete.is_(True),
        UsageMetric.category_taxonomy_version == CURRENT_CATEGORY_TAXONOMY.value,
        UsageMetric.window_start >= floor,
        UsageMetric.window_end <= min(now, period.end),
        UsageMetric.observed_category.in_(period.categories),
        UsageMetric.observed_duration_seconds > 0,
    )


async def _suppressed(
    db: AsyncSession,
    profile_id: UUID,
    preference: InterventionPreference,
    period: RulePeriod,
    now: datetime,
) -> bool:
    # Status deliberately excluded: responding never resets suppression.
    # After a configuration/time-zone edit, a conservative 24h guard protects
    # against relabeling the previous day/night. No new ledger is needed.
    return (
        await db.scalar(
            select(Intervention.id)
            .where(
                Intervention.profile_id == profile_id,
                Intervention.strategy_name == "rules",
                Intervention.strategy_version == GENERAL_RULES_VERSION,
                Intervention.reason_code == period.reason,
                or_(
                    Intervention.generated_at >= period.start,
                    (Intervention.generated_at < preference.general_rules_valid_from)
                    & (Intervention.generated_at > now - timedelta(hours=24)),
                ),
            )
            .limit(1)
        )
        is not None
    )


def _result(
    reason: str,
    *,
    seconds: int = 0,
    threshold: int = 1,
    style: str = "brief",
    evidence: RuleEvidence | None = None,
) -> DetectionResult:
    decision = reason in {RECREATIONAL_REASON, REST_REASON}
    messages = {
        RECREATIONAL_REASON: {
            "brief": "Has alcanzado el límite que elegiste para aplicaciones recreativas. "
            "¿Quieres desconectarte un momento?",
            "reflective": "Has alcanzado tu límite de aplicaciones recreativas. "
            "¿Te serviría una pausa sin pantalla? Tú decides.",
            "practical": "Alcanzaste tu límite de aplicaciones recreativas. "
            "Puedes abrir una pausa sin pantalla para desconectarte.",
        },
        REST_REASON: {
            "brief": "Estás utilizando el teléfono dentro de tu horario de descanso. "
            "¿Te gustaría prepararte para descansar?",
            "reflective": "Estás usando el teléfono en tu horario de descanso. "
            "¿Te serviría una pausa de respiración para relajarte?",
            "practical": "Estás usando el teléfono en tu horario de descanso. "
            "Puedes abrir una pausa de respiración para relajarte.",
        },
    }
    return DetectionResult(
        decision,
        round(min(seconds / threshold, 1.0), 4),
        reason,
        messages[reason].get(style, messages[reason]["brief"]) if decision else "",
        f"Segundos observados autorizados: {seconds}; umbral elegido: {threshold}. "
        "Suma como límite inferior; sin estimar tiempo no observado."
        if decision
        else "No hay evidencia cotidiana elegible para intervenir.",
        "rules",
        GENERAL_RULES_VERSION,
        evidence,
    )


async def evaluate_general_usage(
    db: AsyncSession,
    profile_id: UUID,
    payload: UsageMetricCreate,
    guiding_id: UUID | None,
    preference: InterventionPreference | None,
    now: datetime,
) -> DetectionResult:
    if payload.coverage_complete is not True:
        return _result(
            "general_usage_incomplete_coverage"
            if payload.coverage_complete is False
            else "general_usage_unknown_coverage"
        )
    if guiding_id is None:
        return _result("general_usage_missing_guiding_intention")
    scope = await _scope(db, profile_id, preference, now)
    if scope is None:
        return _result("general_usage_rule_unavailable")
    guiding, period, floor = scope
    start, end = utc(payload.window_start), utc(payload.window_end)
    if (
        payload.capture_context != "general_usage_v1"
        or payload.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY
        or guiding.id != guiding_id
        or start < floor
        or end > min(now, period.end)
        or end < now - timedelta(seconds=settings.metric_intervention_max_age_seconds)
        or payload.observed_category.value not in period.categories
        or payload.observed_duration_seconds <= 0
    ):
        return _result("general_usage_evidence_ineligible")
    assert preference is not None
    if await _suppressed(db, profile_id, preference, period, now):
        return _result("general_usage_period_suppressed")
    rows = (
        await db.scalars(
            select(UsageMetric).where(
                *_evidence_conditions(profile_id, guiding.id, period, floor, now)
            )
        )
    ).all()
    # BE-8 partition validation under the same lock guarantees nonoverlapping
    # windows, unique category rows and a physical duration budget per window.
    # Candidate has not yet been inserted; every persisted row contributes once.
    seconds = payload.observed_duration_seconds + sum(r.observed_duration_seconds for r in rows)
    evidence = None
    if settings.ml_shadow_enabled and seconds >= period.threshold:
        selected: list[RuleRow] = [
            (
                row.id,
                utc(row.window_start),
                utc(row.window_end),
                row.observed_category,
                row.observed_duration_seconds,
                row.opening_count,
                True,
            )
            for row in rows
        ]
        selected.append(
            (
                None,
                start,
                end,
                payload.observed_category.value,
                payload.observed_duration_seconds,
                payload.opening_count,
                True,
            )
        )
        evidence = RuleEvidence(
            "general_usage_v1",
            "unknown",
            "rest" if period.reason == REST_REASON else "social_media",
            floor,
            min(now, period.end),
            period.end,
            period.threshold,
            tuple(selected),
            period_start=period.start,
        )
    return _result(
        period.reason if seconds >= period.threshold else "general_usage_below_threshold",
        seconds=seconds,
        threshold=period.threshold,
        style=preference.support_style,
        evidence=evidence,
    )


async def general_delivery_filter(
    db: AsyncSession, profile_id: UUID, preference: InterventionPreference, now: datetime
) -> ColumnElement[bool]:
    scope = await _scope(db, profile_id, preference, now)
    eligible: ColumnElement[bool] = false()
    if scope is not None:
        guiding, period, floor = scope
        eligible = Intervention.usage_metric_id.in_(
            select(UsageMetric.id).where(
                *_evidence_conditions(profile_id, guiding.id, period, floor, now),
                UsageMetric.window_end
                >= now - timedelta(seconds=settings.metric_intervention_max_age_seconds),
                UsageMetric.strategy_name == "rules",
                UsageMetric.strategy_version == GENERAL_RULES_VERSION,
                UsageMetric.detection_reason == period.reason,
            )
        ) & (Intervention.reason_code == period.reason)
    return or_(Intervention.strategy_version != GENERAL_RULES_VERSION, eligible)
