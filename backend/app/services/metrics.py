import hashlib
import json
from dataclasses import dataclass, replace
from datetime import UTC, datetime, timedelta
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from sqlalchemy import and_, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from starlette.concurrency import run_in_threadpool

from app.core.config import settings
from app.core.errors import ConflictError, NotFoundError
from app.domain.enums import (
    ConsentAction,
    ConsentType,
    DetectionContextType,
    FocusOutcome,
    IntentionStatus,
)
from app.domain.intervention_frequency import effective_intervention_limit
from app.domain.taxonomy import ActivityCategory
from app.ml.dataset import FEATURE_VERSION, ExcludedSample, validate_feature_snapshot
from app.models import (
    AnonymousProfile,
    ConsentEvent,
    DeletionReceipt,
    FocusSession,
    GuidingIntention,
    Intention,
    Intervention,
    InterventionPreference,
    UsageMetric,
)
from app.schemas.mvp import UsageMetricCreate
from app.services.consents import require_usage_metrics_consent
from app.services.detection import DetectionInput, DetectionResult, DetectionStrategy
from app.services.focus import focus_events, utc, work_intervals
from app.services.general_usage_rules import GENERAL_RULES_VERSION, evaluate_general_usage
from app.services.session_offtask import SessionEvidence, evaluate_session_offtask
from app.services.shadow_evidence import capture_evidence
from app.services.usage_capture import (
    validate_capture_consent,
    validate_focus_partition,
    validate_general_focus_boundary,
    validate_general_partition,
)

_OPEN_WORK_END = datetime.max.replace(tzinfo=UTC)


@dataclass(frozen=True, slots=True)
class DetectionContext:
    context_type: DetectionContextType
    declared_category: ActivityCategory | None
    planned_duration_seconds: int | None
    is_valid: bool
    session_evidence: SessionEvidence | None = None


@dataclass(frozen=True, slots=True)
class MetricRecordResult:
    metric: UsageMetric
    intervention: Intervention | None
    replayed: bool
    shadow_captured: bool = False


def metric_payload_fingerprint(payload: UsageMetricCreate) -> str:
    normalized_payload = payload.model_copy(
        update={
            "window_start": payload.window_start.astimezone(UTC),
            "window_end": payload.window_end.astimezone(UTC),
        }
    )

    values = normalized_payload.model_dump(mode="json", exclude={"client_metric_id"})
    # Preserve the replay fingerprint of clients predating coverage metadata.
    if values["coverage_complete"] is None:
        values.pop("coverage_complete")
    if values["capture_context"] is None:
        values.pop("capture_context")
    canonical = json.dumps(
        values,
        sort_keys=True,
        separators=(",", ":"),
    )
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def _time_is_quiet(now: datetime, preference: InterventionPreference) -> bool:
    if preference.quiet_start is None or preference.quiet_end is None:
        return False

    # Protección ante datos heredados o escrituras fuera del contrato.
    # Nunca comparar horas con zona contra horas locales sin zona.
    if preference.quiet_start.tzinfo is not None or preference.quiet_end.tzinfo is not None:
        return True

    try:
        local_time = now.astimezone(ZoneInfo(preference.time_zone)).time().replace(tzinfo=None)
    except (ZoneInfoNotFoundError, ValueError, TypeError):
        # Stored preferences can predate validation; never expose their contents
        # or create an intervention when quiet hours cannot be evaluated.
        return True

    if preference.quiet_start <= preference.quiet_end:
        return preference.quiet_start <= local_time < preference.quiet_end

    return local_time >= preference.quiet_start or local_time < preference.quiet_end


def support_delivery_allowed(preference: InterventionPreference, now: datetime) -> bool:
    if preference.suggestions_enabled is False or preference.support_style == "disabled":
        return False
    if preference.paused_until is not None:
        paused_until = preference.paused_until
        if paused_until.tzinfo is None:
            paused_until = paused_until.replace(tzinfo=UTC)
        if paused_until > now:
            return False
    if (
        _time_is_quiet(now, preference)
        or effective_intervention_limit(preference.max_per_24_hours) == 0
    ):
        return False
    return True


def intervention_delivery_allowed(preference: InterventionPreference, now: datetime) -> bool:
    return preference.intention_deviation_enabled is not False and support_delivery_allowed(
        preference, now
    )


async def _intervention_count_if_allowed(
    db: AsyncSession, profile_id: UUID, preference: InterventionPreference, now: datetime
) -> int | None:
    if not intervention_delivery_allowed(preference, now):
        return None
    count = await db.scalar(
        select(func.count(Intervention.id)).where(
            Intervention.profile_id == profile_id,
            Intervention.generated_at >= now - timedelta(hours=24),
        )
    )
    count = count or 0
    return count if count < effective_intervention_limit(preference.max_per_24_hours) else None


def _window_fully_contained(
    metric_start: datetime,
    metric_end: datetime,
    context_start: datetime,
    context_end: datetime,
) -> bool:
    """Require the entire metric window to fit within its context."""
    return context_start <= metric_start and metric_end <= context_end


async def _resolve_context(
    db: AsyncSession, profile_id: UUID, payload: UsageMetricCreate
) -> DetectionContext:
    if payload.capture_context == "general_usage_v1":
        return DetectionContext(DetectionContextType.GENERAL_USAGE_V1, None, None, False)
    if payload.intention_id is not None:
        intention = await db.scalar(
            select(Intention).where(
                Intention.id == payload.intention_id, Intention.profile_id == profile_id
            )
        )
        if intention is None:
            raise NotFoundError("Intention")
        planned_seconds = (
            int((intention.ends_at - intention.starts_at).total_seconds())
            if intention.ends_at is not None
            else None
        )
        valid = (
            intention.status != IntentionStatus.CANCELLED
            and intention.ends_at is not None
            and _window_fully_contained(
                payload.window_start,
                payload.window_end,
                intention.starts_at,
                intention.ends_at,
            )
            and intention.category_taxonomy_version == payload.category_taxonomy_version.value
        )
        return DetectionContext(
            context_type=DetectionContextType.INTENTION,
            declared_category=ActivityCategory(intention.category),
            planned_duration_seconds=planned_seconds,
            is_valid=valid,
        )

    if payload.focus_session_id is not None:
        focus_session = await db.scalar(
            select(FocusSession).where(
                FocusSession.id == payload.focus_session_id,
                FocusSession.profile_id == profile_id,
            )
        )
        if focus_session is None:
            raise NotFoundError("Focus session")
        context_end = (
            utc(focus_session.ended_at)
            if focus_session.ended_at is not None
            else (
                utc(focus_session.started_at)
                + timedelta(seconds=focus_session.planned_duration_seconds)
            )
        )
        valid = (
            focus_session.outcome != FocusOutcome.ABANDONED
            and _window_fully_contained(
                payload.window_start,
                payload.window_end,
                utc(focus_session.started_at),
                context_end,
            )
            and focus_session.category_taxonomy_version == payload.category_taxonomy_version.value
        )
        session_evidence = None
        if focus_session.timing_version is not None:
            timeline = await focus_events(db, profile_id, focus_session.id)
            # An open work phase has no recorded end. Candidate capture times
            # are checked separately before they can trigger accumulation.
            intervals = work_intervals(focus_session, timeline, _OPEN_WORK_END)
            # The plan can describe one block. Explicit work intervals, bounded
            # by the session end, establish context across all recorded blocks.
            valid = (
                focus_session.timing_version == "focus-v1"
                and focus_session.outcome != FocusOutcome.ABANDONED
                and focus_session.category_taxonomy_version
                == payload.category_taxonomy_version.value
                and any(
                    _window_fully_contained(payload.window_start, payload.window_end, start, end)
                    for start, end in intervals
                )
            )
            intention = None
            if valid and focus_session.intention_id is not None:
                intention = await db.scalar(
                    select(Intention).where(
                        Intention.id == focus_session.intention_id,
                        Intention.profile_id == profile_id,
                    )
                )
                valid = (
                    intention is not None
                    and intention.status != IntentionStatus.CANCELLED
                    and intention.category == focus_session.category
                    and intention.category_taxonomy_version
                    == focus_session.category_taxonomy_version
                    and utc(intention.starts_at) <= payload.window_start
                    and (intention.ends_at is None or payload.window_end <= utc(intention.ends_at))
                )
            if focus_session.timing_version == "focus-v1":
                session_evidence = SessionEvidence(
                    session_id=focus_session.id,
                    active=focus_session.outcome == FocusOutcome.ACTIVE
                    and focus_session.ended_at is None,
                    in_work_phase=bool(timeline) and timeline[-1].phase_after == "work",
                    started_at=utc(focus_session.started_at),
                    work_intervals=intervals,
                    intention_start=utc(intention.starts_at) if intention is not None else None,
                    intention_end=utc(intention.ends_at)
                    if intention is not None and intention.ends_at is not None
                    else None,
                )
        return DetectionContext(
            context_type=DetectionContextType.FOCUS_SESSION,
            declared_category=ActivityCategory(focus_session.category),
            planned_duration_seconds=focus_session.planned_duration_seconds,
            is_valid=valid,
            session_evidence=session_evidence,
        )

    return DetectionContext(
        context_type=DetectionContextType.NONE,
        declared_category=None,
        planned_duration_seconds=None,
        is_valid=False,
    )


async def _existing_metric(
    db: AsyncSession, profile_id: UUID, client_metric_id: UUID
) -> tuple[UsageMetric, Intervention | None] | None:
    metric = await db.scalar(
        select(UsageMetric).where(
            UsageMetric.profile_id == profile_id,
            UsageMetric.client_metric_id == client_metric_id,
        )
    )
    if metric is None:
        return None
    intervention = await db.scalar(
        select(Intervention).where(Intervention.usage_metric_id == metric.id)
    )
    return metric, intervention


async def record_metric_and_detect(
    db: AsyncSession,
    profile: AnonymousProfile,
    payload: UsageMetricCreate,
    strategy: DetectionStrategy,
) -> MetricRecordResult:
    fingerprint = metric_payload_fingerprint(payload)
    if payload.capture_context is not None:
        payload = payload.model_copy(
            update={
                "window_start": payload.window_start.astimezone(UTC),
                "window_end": payload.window_end.astimezone(UTC),
            }
        )

    # Serialize consent changes and metric writes for this profile until the
    # current transaction commits or rolls back.
    locked_profile_id = await db.scalar(
        select(AnonymousProfile.id).where(AnonymousProfile.id == profile.id).with_for_update()
    )
    if locked_profile_id is None:
        raise NotFoundError("Profile")

    # The consent must be read only after acquiring the same profile lock used
    # by consent revocations.
    await require_usage_metrics_consent(db, profile.id)
    await validate_capture_consent(db, profile.id, payload)

    existing = await _existing_metric(db, profile.id, payload.client_metric_id)
    if existing is not None:
        existing_metric, existing_intervention = existing
        if existing_metric.payload_fingerprint != fingerprint:
            raise ConflictError("client_metric_id was already used with different content")
        return MetricRecordResult(existing_metric, existing_intervention, replayed=True)

    context = await _resolve_context(db, profile.id, payload)
    if payload.capture_context == "focus_work_v1" and (
        not context.is_valid or context.session_evidence is None
    ):
        raise ConflictError("focus_work_v1 requires a window contained in a focus-v1 work block")
    if payload.coverage_complete is False or (
        payload.capture_context is not None and payload.coverage_complete is not True
    ):
        context = replace(context, is_valid=False)
    overlap_scope = and_(
        UsageMetric.observed_category == payload.observed_category,
        UsageMetric.category_taxonomy_version == payload.category_taxonomy_version.value,
    )
    if payload.capture_context != "general_usage_v1":
        overlap_scope = or_(
            overlap_scope, UsageMetric.context_type == DetectionContextType.GENERAL_USAGE_V1
        )
    overlapping_metric_id = await db.scalar(
        select(UsageMetric.id)
        .where(
            UsageMetric.profile_id == profile.id,
            overlap_scope,
            UsageMetric.window_start < payload.window_end,
            UsageMetric.window_end > payload.window_start,
        )
        .limit(1)
    )
    if overlapping_metric_id is not None:
        raise ConflictError("Usage metric window overlaps existing data")
    if payload.capture_context == "general_usage_v1":
        await validate_general_focus_boundary(db, profile.id, payload)
        await validate_general_partition(db, profile.id, payload)
    elif payload.focus_session_id is not None:
        await validate_focus_partition(db, profile.id, payload.focus_session_id, payload)

    guiding_intention_id = await db.scalar(
        select(GuidingIntention.id)
        .where(
            GuidingIntention.profile_id == profile.id,
            GuidingIntention.started_at <= payload.window_start,
            or_(
                GuidingIntention.ended_at.is_(None), GuidingIntention.ended_at >= payload.window_end
            ),
        )
        .order_by(GuidingIntention.started_at.desc(), GuidingIntention.id.desc())
        .limit(1)
    )

    now = datetime.now(UTC)
    is_old = payload.window_end.astimezone(UTC) < now - timedelta(
        seconds=settings.metric_intervention_max_age_seconds
    )
    window_seconds = int((payload.window_end - payload.window_start).total_seconds())
    # The existing profile preference is the only source of the local time zone.
    preference = await db.get(InterventionPreference, profile.id, populate_existing=True)
    detection_input = DetectionInput(
        declared_category=context.declared_category,
        observed_category=payload.observed_category,
        window_duration_seconds=window_seconds,
        observed_duration_seconds=payload.observed_duration_seconds,
        planned_duration_seconds=context.planned_duration_seconds,
        opening_count=payload.opening_count,
        context_type=context.context_type,
        context_is_valid=context.is_valid,
        category_taxonomy_version=payload.category_taxonomy_version,
        window_start=payload.window_start,
        time_zone=preference.time_zone if preference is not None else None,
    )
    features = detection_input.build_feature_record()
    if not isinstance(features, ExcludedSample):
        features = validate_feature_snapshot(features.to_dict())
    privacy_review = False
    if (
        settings.detection_backend == "random_forest"
        and payload.capture_context != "general_usage_v1"
    ):
        times = (
            select(ConsentEvent.occurred_at)
            .where(
                ConsentEvent.consent_type == ConsentType.MODEL_TRAINING,
                ConsentEvent.action == ConsentAction.REVOKED,
            )
            .union_all(
                select(DeletionReceipt.completed_at).where(
                    DeletionReceipt.subject_digest.is_not(None)
                )
            )
            .subquery()
        )
        restrictions = select(times.c.occurred_at).limit(1)
        if settings.detection_privacy_reviewed_at is not None:
            restrictions = restrictions.where(
                times.c.occurred_at > settings.detection_privacy_reviewed_at
            )
        privacy_review = await db.scalar(restrictions) is not None
    session_evidence = context.session_evidence if settings.detection_backend == "rules" else None
    if payload.capture_context == "general_usage_v1":
        result = await evaluate_general_usage(
            db, profile.id, payload, guiding_intention_id, preference, now
        )
    elif session_evidence is not None and session_evidence.active and not is_old:
        result = await evaluate_session_offtask(
            db,
            profile.id,
            session_evidence,
            payload,
            context.declared_category,
            context.is_valid,
            now,
        )
    elif privacy_review:
        result = DetectionResult(
            False,
            0.0,
            "privacy_review_required",
            "",
            "El modelo requiere revisar procedencia y retirada o reentrenamiento "
            "tras una solicitud de privacidad.",
            strategy.name,
            strategy.version,
        )
    else:
        result = await run_in_threadpool(strategy.evaluate, detection_input)
    metric = UsageMetric(
        client_metric_id=payload.client_metric_id,
        profile_id=profile.id,
        intention_id=payload.intention_id,
        focus_session_id=payload.focus_session_id,
        guiding_intention_id=guiding_intention_id,
        context_type=context.context_type,
        declared_category=context.declared_category,
        observed_category=payload.observed_category,
        category_taxonomy_version=payload.category_taxonomy_version.value,
        window_start=payload.window_start,
        window_end=payload.window_end,
        window_duration_seconds=window_seconds,
        observed_duration_seconds=payload.observed_duration_seconds,
        coverage_complete=payload.coverage_complete,
        planned_duration_seconds=context.planned_duration_seconds,
        opening_count=payload.opening_count,
        payload_fingerprint=fingerprint,
        strategy_name=result.strategy_name,
        strategy_version=result.strategy_version,
        divergence_detected=result.should_intervene,
        detection_score=result.score,
        detection_reason=result.reason_code,
        feature_version=FEATURE_VERSION,
        feature_snapshot=None if isinstance(features, ExcludedSample) else features.to_dict(),
        feature_exclusion_reason=features.reason.value
        if isinstance(features, ExcludedSample)
        else None,
    )
    if payload.capture_context == "general_usage_v1":
        # The general decision and its evidence share the captured decision time;
        # never persist generated_at before the associated metric's created_at.
        metric.created_at = now
    db.add(metric)
    try:
        await db.flush()
    except IntegrityError as exc:
        await db.rollback()
        existing = await _existing_metric(db, profile.id, payload.client_metric_id)
        if existing is None:
            raise
        existing_metric, existing_intervention = existing
        if existing_metric.payload_fingerprint != fingerprint:
            raise ConflictError("client_metric_id was already used with different content") from exc
        return MetricRecordResult(existing_metric, existing_intervention, replayed=True)

    intervention: Intervention | None = None
    previous_interventions = None
    if (
        result.should_intervene
        and not is_old
        and (session_evidence is None or session_evidence.active)
        and preference is not None
    ):
        previous_interventions = await _intervention_count_if_allowed(
            db, profile.id, preference, now
        )
    if previous_interventions is not None and preference is not None:
        intervention = Intervention(
            profile_id=profile.id,
            intention_id=metric.intention_id,
            usage_metric_id=metric.id,
            strategy_name=result.strategy_name,
            strategy_version=result.strategy_version,
            score=result.score,
            reason_code=result.reason_code,
            message=result.message
            if result.strategy_version == GENERAL_RULES_VERSION
            else {
                "reflective": (
                    "¿Cómo se relaciona lo que estás haciendo con tu intención? "
                    "Puedes decidir continuar."
                ),
                "practical": (
                    "Puedes volver a tu actividad, hacer una pausa breve "
                    "o continuar de forma intencional."
                ),
            }.get(preference.support_style, result.message),
            explanation=result.explanation,
        )
        if result.strategy_version == GENERAL_RULES_VERSION:
            intervention.generated_at = now
        db.add(intervention)

    shadow_captured = False
    try:
        if (
            intervention is not None
            and result.evidence is not None
            and previous_interventions is not None
        ):
            await db.flush()
            shadow_captured = await capture_evidence(
                db, intervention, result.evidence, now, previous_interventions
            )
        await db.commit()
    except IntegrityError as exc:
        await db.rollback()
        existing = await _existing_metric(db, profile.id, payload.client_metric_id)
        if existing is None:
            raise
        existing_metric, existing_intervention = existing
        if existing_metric.payload_fingerprint != fingerprint:
            raise ConflictError("client_metric_id was already used with different content") from exc
        return MetricRecordResult(existing_metric, existing_intervention, replayed=True)

    await db.refresh(metric)
    if intervention is not None:
        await db.refresh(intervention)
    return MetricRecordResult(metric, intervention, replayed=False, shadow_captured=shadow_captured)
