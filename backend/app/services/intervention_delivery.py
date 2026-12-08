"""Owner-serialized delivery snapshots; no publication, claims or receipt persistence."""

from datetime import UTC, datetime, timedelta
from typing import Literal
from uuid import UUID

from sqlalchemy import Select, false, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.domain.enums import (
    ConsentAction,
    ConsentType,
    DetectionContextType,
    FocusOutcome,
    GuidingIntentionArea,
    IntentionStatus,
    InterventionStatus,
)
from app.domain.requested_interventions import MANUAL_STRATEGY
from app.models import (
    ConsentEvent,
    FocusSession,
    Intention,
    Intervention,
    InterventionPreference,
    UsageMetric,
)
from app.schemas.mvp import InterventionDelivery, InterventionRead
from app.services.consents import (
    consent_is_active,
    latest_consent_event,
    usage_metrics_notice_versions,
)
from app.services.focus import focus_events, utc
from app.services.general_usage_rules import (
    GENERAL_RULES_VERSION,
    general_delivery_filter,
    rule_period,
)
from app.services.metrics import intervention_delivery_allowed

DeliveryChannel = Literal["in_app", "android"]
SNAPSHOT_MAX_AGE = timedelta(seconds=60)


async def delivery_statement(
    db: AsyncSession, profile_id: UUID, now: datetime, channel: DeliveryChannel
) -> tuple[Select[tuple[Intervention]], InterventionPreference | None]:
    # Caller holds the owner/session locks and captures now after acquiring them.
    statement = select(Intervention).where(Intervention.profile_id == profile_id)
    preference = await db.get(InterventionPreference, profile_id, populate_existing=True)
    if (
        preference is None
        or not intervention_delivery_allowed(preference, now)
        or (channel == "android" and not preference.notifications_enabled)
        or not await consent_is_active(db, profile_id, ConsentType.USAGE_METRICS_PROCESSING)
    ):
        return statement.where(false()), preference

    sessions = await db.scalars(
        select(FocusSession).where(
            FocusSession.profile_id == profile_id,
            FocusSession.outcome == FocusOutcome.ACTIVE,
            FocusSession.ended_at.is_(None),
            FocusSession.started_at <= now,
        )
    )
    active_work = []
    for session in sessions:
        work_start = utc(session.started_at)
        if session.timing_version == "focus-v1":
            timeline = await focus_events(db, profile_id, session.id)
            if not timeline or timeline[-1].phase_after != "work":
                continue
            work_start = utc(timeline[-1].occurred_at)
        active_work.append(
            (UsageMetric.focus_session_id == session.id) & (UsageMetric.window_start >= work_start)
        )

    # Legacy focus/intention notifications were previously timeless. Keep history
    # accessible but require recent evidence and a still active context to deliver.
    context = or_(
        UsageMetric.context_type == DetectionContextType.GENERAL_USAGE_V1,
        (UsageMetric.context_type == DetectionContextType.FOCUS_SESSION)
        & or_(false(), *active_work),
        (UsageMetric.context_type == DetectionContextType.INTENTION)
        & UsageMetric.intention_id.in_(
            select(Intention.id).where(
                Intention.profile_id == profile_id,
                Intention.status == IntentionStatus.PLANNED,
                Intention.starts_at <= now,
                or_(Intention.ends_at.is_(None), Intention.ends_at > now),
            )
        ),
    )
    restrictions = select(ConsentEvent.id).where(
        ConsentEvent.profile_id == profile_id,
        ConsentEvent.consent_type == ConsentType.USAGE_METRICS_PROCESSING,
        ConsentEvent.occurred_at > Intervention.generated_at,
        or_(
            ConsentEvent.action != ConsentAction.GRANTED,
            ConsentEvent.notice_version.not_in(usage_metrics_notice_versions()),
        ),
    )
    consent = await latest_consent_event(db, profile_id, ConsentType.USAGE_METRICS_PROCESSING)
    manual_allowed = (
        consent is not None
        and consent.notice_version == settings.usage_metrics_general_notice_version
    )
    statement = statement.where(
        ~restrictions.exists(),
        Intervention.generated_at <= now,
        await general_delivery_filter(db, profile_id, preference, now),
        or_(
            (Intervention.strategy_name == MANUAL_STRATEGY)
            & (True if manual_allowed else false())
            & Intervention.usage_metric_id.in_(
                select(UsageMetric.id).where(UsageMetric.profile_id == profile_id)
            )
            & (
                func.coalesce(Intervention.postponed_until, Intervention.generated_at)
                > now - timedelta(seconds=settings.metric_intervention_max_age_seconds)
            ),
            (Intervention.strategy_name != MANUAL_STRATEGY)
            & Intervention.usage_metric_id.in_(
                select(UsageMetric.id).where(
                    UsageMetric.profile_id == profile_id,
                    UsageMetric.window_end <= now,
                    UsageMetric.window_end
                    > now - timedelta(seconds=settings.metric_intervention_max_age_seconds),
                    context,
                )
            ),
        ),
        or_(
            Intervention.status == InterventionStatus.PENDING,
            (Intervention.status == InterventionStatus.POSTPONED)
            & (Intervention.postponed_until <= now),
        ),
    )
    return statement, preference


async def delivery_reads(
    db: AsyncSession,
    rows: list[Intervention],
    preference: InterventionPreference | None,
    now: datetime,
    channel: DeliveryChannel,
) -> list[InterventionRead]:
    if not rows:
        return []
    assert preference is not None
    metric_ids = [row.usage_metric_id for row in rows]
    metrics = {
        metric.id: metric
        for metric in await db.scalars(
            select(UsageMetric).where(
                UsageMetric.profile_id == rows[0].profile_id,
                UsageMetric.id.in_(metric_ids),
            )
        )
    }
    results = []
    for row in rows:
        if row.strategy_name == MANUAL_STRATEGY:
            evidence_at = utc(row.postponed_until or row.generated_at)
        else:
            evidence_at = utc(metrics[row.usage_metric_id].window_end)
        expiry = min(
            now + SNAPSHOT_MAX_AGE,
            evidence_at + timedelta(seconds=settings.metric_intervention_max_age_seconds),
        )
        if row.strategy_version == GENERAL_RULES_VERSION:
            area = (
                GuidingIntentionArea.REST
                if row.reason_code == "rest_usage_minimum_reached"
                else GuidingIntentionArea.SOCIAL_MEDIA
            )
            period = rule_period(now, preference, area)
            assert period is not None
            expiry = min(expiry, period.end)
        due = utc(row.postponed_until or row.generated_at)
        # Same initial key as LocalReminders. A later postponement changes only
        # the occurrence, not the persistent Intervention ID. Never key by poll time.
        due_ms = (due - datetime(1970, 1, 1, tzinfo=UTC)) // timedelta(milliseconds=1)
        occurrence = f"intervention:{row.id}:{due_ms}"
        result = InterventionRead.model_validate(row)
        result.delivery = InterventionDelivery(
            channel=channel, occurrence_key=occurrence, checked_at=now, expires_at=expiry
        )
        results.append(result)
    return results
