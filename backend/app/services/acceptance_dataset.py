"""Read-only, fail-closed acceptance extraction; no historical snapshot repair."""

from collections.abc import AsyncIterator
from datetime import datetime
from enum import StrEnum
from uuid import UUID

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.enums import ConsentAction, ConsentType, DetectionContextType
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml import accumulated
from app.ml.acceptance import (
    AcceptanceRow,
    AccumulatedAcceptanceRow,
    DataOrigin,
    SourceEntry,
    SourceRegistry,
    acceptance_label,
    utc,
)
from app.ml.candidate import Pseudonymizer
from app.ml.dataset import FEATURE_VERSION, BinaryLabel, ExcludedSample, validate_feature_snapshot
from app.models import (
    AcceptanceShadow,
    AnonymousProfile,
    ConsentEvent,
    FocusSession,
    Intention,
    Intervention,
    InterventionResponseEvent,
    UsageMetric,
)
from app.services.consents import current_notice_version
from app.services.privacy import subject_digest
from app.services.shadow_evidence import authorized_evidence
from app.services.training_dataset import ExtractionResult, _consent_exclusion


class AcceptanceExclusion(StrEnum):
    OWNER_MISSING = "owner_missing"
    COVERAGE = "coverage_not_complete"
    CONTEXT = "invalid_context"
    SNAPSHOT = "invalid_or_missing_snapshot"
    VERSION = "incompatible_versions"
    ACCUMULATED = "accumulated_evidence_unavailable"
    STRATEGY = "unverified_rule_eligibility"
    INTERVENTION = "missing_or_cross_owner_intervention"
    RESPONSE = "ambiguous_or_inconsistent_response_history"
    ORIGIN = "unverified_or_incompatible_origin"
    REVOKED = "revoked_since_capture"
    DUPLICATE = "duplicate_capture_payload"


async def conclusive_response(
    db: AsyncSession, intervention: Intervention, as_of: datetime
) -> BinaryLabel | None:
    # Validate all events, including corrupt cross-owner or future history.
    responses = list(
        await db.scalars(
            select(InterventionResponseEvent).where(
                InterventionResponseEvent.intervention_id == intervention.id
            )
        )
    )
    return acceptance_label(intervention, responses, as_of=as_of)


async def iter_accumulated_acceptance_rows(
    db: AsyncSession,
    pseudonymizer: Pseudonymizer,
    *,
    as_of: datetime,
    registry: SourceRegistry,
    data_origin: DataOrigin = "verified_real",
    batch_size: int = 500,
) -> AsyncIterator[ExtractionResult]:
    if type(batch_size) is not int or not 1 <= batch_size <= 10_000:
        raise ValueError("Invalid batch size.")
    if as_of.tzinfo is None or data_origin not in ("verified_real", "synthetic"):
        raise ValueError("Invalid extraction policy.")
    sources = registry.index()
    last_id: UUID | None = None
    with db.no_autoflush:
        while True:
            statement = (
                select(AcceptanceShadow, Intervention)
                .join(Intervention, Intervention.id == AcceptanceShadow.intervention_id)
                .where(AcceptanceShadow.captured_at <= as_of)
                .order_by(AcceptanceShadow.intervention_id)
                .limit(batch_size)
            )
            if last_id is not None:
                statement = statement.where(AcceptanceShadow.intervention_id > last_id)
            batch = (await db.execute(statement)).all()
            for shadow, intervention in batch:
                last_id = shadow.intervention_id
                evidence = await authorized_evidence(db, shadow, as_of)
                if evidence is None:
                    yield ExtractionResult(exclusion=AcceptanceExclusion.REVOKED)
                    continue
                expected_rule = (
                    accumulated.FOCUS_RULE
                    if evidence.context_type == "focus_session"
                    else accumulated.GENERAL_RULE
                )
                if (
                    intervention.profile_id != shadow.profile_id
                    or intervention.strategy_name != "rules"
                    or intervention.strategy_version != expected_rule
                    or utc(intervention.generated_at) < utc(shadow.captured_at)
                ):
                    yield ExtractionResult(exclusion=AcceptanceExclusion.INTERVENTION)
                    continue
                rows = {
                    row.metric_id or intervention.usage_metric_id: row for row in evidence.windows
                }
                if len(rows) != len(evidence.windows) or not await _verified_sources(
                    db, rows, intervention, evidence.context_type, sources, data_origin
                ):
                    yield ExtractionResult(exclusion=AcceptanceExclusion.ORIGIN)
                    continue
                label = await conclusive_response(db, intervention, as_of)
                if label is None:
                    yield ExtractionResult(exclusion=AcceptanceExclusion.RESPONSE)
                    continue
                yield ExtractionResult(
                    row=AccumulatedAcceptanceRow(
                        pseudonymizer.group_key(shadow.profile_id),
                        pseudonymizer.evidence_key(intervention.id),
                        evidence.predictors(),
                        label,
                    ),
                    subject_digest=subject_digest(shadow.profile_id),
                )
            if len(batch) < batch_size:
                return


async def _verified_sources(
    db: AsyncSession,
    windows: dict[UUID, accumulated.EvidenceWindow],
    intervention: Intervention,
    context: str,
    sources: dict[UUID, SourceEntry],
    origin: DataOrigin,
) -> bool:
    ids = tuple(windows)
    for offset in range(0, len(ids), 500):
        keys = ids[offset : offset + 500]
        metrics = (await db.scalars(select(UsageMetric).where(UsageMetric.id.in_(keys)))).all()
        if len(metrics) != len(keys):
            return False
        for metric in metrics:
            window = windows[metric.id]
            source = sources.get(metric.id)
            if (
                source is None
                or source.origin != origin
                or source.payload_fingerprint != metric.payload_fingerprint
                or metric.profile_id != intervention.profile_id
                or metric.context_type != context
                or metric.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY
                or metric.coverage_complete is not True
                or utc(metric.created_at) > utc(intervention.generated_at)
                or utc(metric.window_start) != window.start
                or utc(metric.window_end) != window.end
                or metric.observed_category != window.category
                or metric.observed_duration_seconds != window.observed_seconds
                or metric.opening_count != window.opening_count
            ):
                return False
    return True


async def _eligible_features(
    db: AsyncSession, metric: UsageMetric, intervention: Intervention | None
) -> AcceptanceExclusion | None:
    if metric.coverage_complete is not True:
        return AcceptanceExclusion.COVERAGE
    if metric.strategy_version in {"rules-session-v1", "rules-general-v1"} or (
        intervention is not None
        and intervention.strategy_version in {"rules-session-v1", "rules-general-v1"}
    ):
        return AcceptanceExclusion.ACCUMULATED
    if (
        metric.strategy_name != "rules"
        or metric.strategy_version != "rules-v1.1"
        or metric.divergence_detected is not True
    ):
        return AcceptanceExclusion.STRATEGY
    if (
        intervention is None
        or intervention.profile_id != metric.profile_id
        or intervention.strategy_name != metric.strategy_name
        or intervention.strategy_version != metric.strategy_version
        or utc(intervention.generated_at) < utc(metric.created_at)
    ):
        return AcceptanceExclusion.INTERVENTION
    if (
        metric.feature_version != FEATURE_VERSION
        or metric.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY
    ):
        return AcceptanceExclusion.VERSION
    features = validate_feature_snapshot(metric.feature_snapshot)
    if isinstance(features, ExcludedSample) or metric.feature_exclusion_reason is not None:
        return AcceptanceExclusion.SNAPSHOT
    # Verify immutable persisted capture values against the snapshot. Do not use
    # today's preferences/session outcome to manufacture historical time features.
    if (
        metric.context_type != features.context_type
        or metric.declared_category != features.declared_category
        or metric.observed_category != features.observed_category
        or metric.window_duration_seconds != features.window_duration_seconds
        or metric.observed_duration_seconds != features.observed_duration_seconds
        or metric.planned_duration_seconds != features.planned_duration_seconds
        or metric.opening_count
        != (None if features.opening_count_missing else features.opening_count)
        # Match metrics.record_metric_and_detect: truncate positive fractional
        # seconds, without a tolerance or rounding the persisted feature value.
        or int((utc(metric.window_end) - utc(metric.window_start)).total_seconds())
        != features.window_duration_seconds
        or utc(metric.window_start) >= utc(metric.window_end)
        or utc(metric.window_end) > utc(metric.created_at)
    ):
        return AcceptanceExclusion.SNAPSHOT
    context: Intention | FocusSession | None = None
    if metric.context_type == DetectionContextType.INTENTION and metric.focus_session_id is None:
        context = await db.get(Intention, metric.intention_id) if metric.intention_id else None
    elif metric.context_type == DetectionContextType.FOCUS_SESSION and metric.intention_id is None:
        context = (
            await db.get(FocusSession, metric.focus_session_id) if metric.focus_session_id else None
        )
    if (
        context is None
        or context.profile_id != metric.profile_id
        or context.category_taxonomy_version != metric.category_taxonomy_version
        or context.category != metric.declared_category
    ):
        return AcceptanceExclusion.CONTEXT
    if isinstance(context, Intention):
        if context.ends_at is None or not utc(context.starts_at) <= utc(metric.window_start) < utc(
            metric.window_end
        ) <= utc(context.ends_at):
            return AcceptanceExclusion.CONTEXT
    else:
        # focus-v1 routes active sessions through accumulated BE-2 evidence.
        # Individual snapshots cannot prove the full context of that decision.
        if context.timing_version is not None:
            return AcceptanceExclusion.ACCUMULATED
        if (
            utc(metric.window_start) < utc(context.started_at)
            or (utc(metric.window_end) - utc(context.started_at)).total_seconds()
            > context.planned_duration_seconds
        ):
            return AcceptanceExclusion.CONTEXT
    return None


async def iter_acceptance_rows(
    db: AsyncSession,
    pseudonymizer: Pseudonymizer,
    *,
    as_of: datetime,
    registry: SourceRegistry,
    data_origin: DataOrigin = "verified_real",
    batch_size: int = 500,
) -> AsyncIterator[ExtractionResult]:
    if type(batch_size) is not int or not 1 <= batch_size <= 10_000:
        raise ValueError("Invalid batch size.")
    if as_of.tzinfo is None or data_origin not in ("verified_real", "synthetic"):
        raise ValueError("Invalid extraction policy.")
    sources = registry.index()
    versions = {
        kind: current_notice_version(kind)
        for kind in (ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING)
    }
    last_id: UUID | None = None
    # A caller's pending ORM objects must never be flushed by extraction.
    with db.no_autoflush:
        while True:
            statement = (
                select(UsageMetric, AnonymousProfile.id, Intervention)
                .outerjoin(AnonymousProfile, AnonymousProfile.id == UsageMetric.profile_id)
                .outerjoin(Intervention, Intervention.usage_metric_id == UsageMetric.id)
                .where(UsageMetric.created_at <= as_of)
                .order_by(UsageMetric.id)
                .limit(batch_size)
            )
            if last_id is not None:
                statement = statement.where(UsageMetric.id > last_id)
            batch = (await db.execute(statement)).all()
            if not batch:
                return
            for metric, owner_id, intervention in batch:
                last_id = metric.id
                reason = None
                if owner_id is None:
                    reason = AcceptanceExclusion.OWNER_MISSING
                elif (reason := await _eligible_features(db, metric, intervention)) is not None:
                    pass
                else:
                    source = sources.get(metric.id)
                    if (
                        source is None
                        or source.origin != data_origin
                        or source.payload_fingerprint != metric.payload_fingerprint
                    ):
                        reason = AcceptanceExclusion.ORIGIN
                if reason is not None:
                    yield ExtractionResult(exclusion=reason)
                    continue
                duplicates = await db.scalar(
                    select(func.count(UsageMetric.id)).where(
                        UsageMetric.profile_id == metric.profile_id,
                        UsageMetric.payload_fingerprint == metric.payload_fingerprint,
                        UsageMetric.created_at <= as_of,
                    )
                )
                if duplicates != 1:
                    yield ExtractionResult(exclusion=AcceptanceExclusion.DUPLICATE)
                    continue
                revoked = await db.scalar(
                    select(ConsentEvent.id)
                    .where(
                        ConsentEvent.profile_id == metric.profile_id,
                        ConsentEvent.consent_type.in_(versions),
                        ConsentEvent.action == ConsentAction.REVOKED,
                        ConsentEvent.occurred_at >= metric.created_at,
                        ConsentEvent.occurred_at <= as_of,
                    )
                    .limit(1)
                )
                if revoked is not None:
                    yield ExtractionResult(exclusion=AcceptanceExclusion.REVOKED)
                    continue
                consent_reason = await _consent_exclusion(db, metric, as_of, versions)
                if consent_reason is not None:
                    yield ExtractionResult(exclusion=consent_reason)
                    continue
                assert intervention is not None
                label = await conclusive_response(db, intervention, as_of)
                if label is None:
                    yield ExtractionResult(exclusion=AcceptanceExclusion.RESPONSE)
                    continue
                features = validate_feature_snapshot(metric.feature_snapshot)
                assert not isinstance(features, ExcludedSample)
                yield ExtractionResult(
                    row=AcceptanceRow(
                        pseudonymizer.group_key(metric.profile_id),
                        pseudonymizer.evidence_key(metric.id),
                        features,
                        label,
                    ),
                    subject_digest=subject_digest(metric.profile_id),
                )
            if len(batch) < batch_size:
                return
