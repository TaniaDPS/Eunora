"""Read-only extraction. The caller supplies a consistent database transaction.

The offline command uses PostgreSQL REPEATABLE READ, READ ONLY. The intervention
status is the canonical final response maintained atomically with response
events by services.interventions; joining the events would multiply samples.
Consent history is resolved at server capture time (not client window time)
and again at extraction time, against the currently required notice versions.
"""

from collections.abc import AsyncIterator
from dataclasses import dataclass, field
from datetime import UTC, datetime
from enum import StrEnum
from uuid import UUID

from sqlalchemy import and_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.enums import ConsentAction, ConsentType, InterventionStatus
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml.acceptance import AcceptanceSample
from app.ml.candidate import CandidateRow, Pseudonymizer
from app.ml.dataset import (
    FEATURE_VERSION,
    DatasetMetadata,
    ExcludedSample,
    ExclusionReason,
    LabelSignals,
    TrainingSample,
    consent_allows_training,
    derive_label,
    validate_feature_snapshot,
)
from app.models import (
    AnonymousProfile,
    ConsentEvent,
    Intervention,
    InterventionFeedback,
    UsageMetric,
)
from app.services.consents import (
    current_notice_version,
    latest_consent_event,
    resolve_consent_state,
)
from app.services.privacy import subject_digest


class ExtractionExclusion(StrEnum):
    REVOKED_CONSENT = "revoked_consent"
    OUTDATED_CONSENT = "outdated_consent"
    MISSING_SNAPSHOT = "missing_snapshot"
    INCOMPATIBLE_FEATURE_VERSION = "incompatible_feature_version"
    INVALID_SNAPSHOT = "invalid_snapshot"
    NO_INTERVENTION = "no_intervention"
    NO_HUMAN_SIGNAL = "no_human_signal"
    DUPLICATE_ROW = "duplicate_row"


@dataclass(frozen=True, slots=True)
class ExtractionResult:
    row: CandidateRow | AcceptanceSample | None = None
    exclusion: StrEnum | None = None
    subject_digest: str | None = field(default=None, repr=False)


async def _consent_exclusion(
    db: AsyncSession,
    metric: UsageMetric,
    as_of: datetime,
    versions: dict[ConsentType, str],
) -> ExtractionExclusion | ExclusionReason | None:
    for at in (as_of, metric.created_at):
        for consent_type, version in versions.items():
            with db.no_autoflush:
                event = await latest_consent_event(db, metric.profile_id, consent_type, as_of=at)
            state = resolve_consent_state(event, consent_type, required_version=version)
            if consent_allows_training(state, consent_type):
                continue
            if state.last_action == ConsentAction.REVOKED:
                return ExtractionExclusion.REVOKED_CONSENT
            if event is not None and not state.is_current:
                return ExtractionExclusion.OUTDATED_CONSENT
            return ExclusionReason.INSUFFICIENT_CONSENT
    return None


async def iter_candidate_rows(
    db: AsyncSession,
    pseudonymizer: Pseudonymizer,
    *,
    as_of: datetime,
    batch_size: int = 500,
) -> AsyncIterator[ExtractionResult]:
    if type(batch_size) is not int or not 1 <= batch_size <= 10_000:
        raise ValueError("Batch size must be between 1 and 10000.")
    if as_of.tzinfo is None or as_of.utcoffset() is None:
        raise ValueError("Extraction time must be timezone-aware.")
    versions = {
        kind: current_notice_version(kind)
        for kind in (ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING)
    }
    last_id: UUID | None = None
    while True:
        statement = (
            select(
                UsageMetric,
                Intervention.id,
                Intervention.status,
                InterventionFeedback.rating,
                InterventionFeedback.false_positive,
            )
            .join(AnonymousProfile, AnonymousProfile.id == UsageMetric.profile_id)
            .outerjoin(
                Intervention,
                and_(
                    Intervention.usage_metric_id == UsageMetric.id,
                    Intervention.profile_id == UsageMetric.profile_id,
                    Intervention.strategy_name != "user_requested",
                ),
            )
            .outerjoin(
                InterventionFeedback,
                and_(
                    InterventionFeedback.intervention_id == Intervention.id,
                    InterventionFeedback.profile_id == UsageMetric.profile_id,
                ),
            )
            .where(UsageMetric.created_at <= as_of)
            .order_by(UsageMetric.id)
            .limit(batch_size)
        )
        if last_id is not None:
            statement = statement.where(UsageMetric.id > last_id)
        # No writes or autoflush, including when used outside the command.
        with db.no_autoflush:
            batch = (await db.execute(statement)).all()
        if not batch:
            return
        for metric, intervention_id, status, rating, false_positive in batch:
            if last_id is not None and metric.id <= last_id:
                yield ExtractionResult(exclusion=ExtractionExclusion.DUPLICATE_ROW)
                continue
            last_id = metric.id
            with db.no_autoflush:
                restriction = await db.scalar(
                    select(ConsentEvent.occurred_at)
                    .where(
                        ConsentEvent.profile_id == metric.profile_id,
                        ConsentEvent.consent_type == ConsentType.MODEL_TRAINING,
                        ConsentEvent.action == ConsentAction.REVOKED,
                        ConsentEvent.occurred_at <= as_of,
                    )
                    .order_by(ConsentEvent.occurred_at.desc())
                    .limit(1)
                )
            if restriction is not None:
                created = (
                    metric.created_at.replace(tzinfo=UTC)
                    if metric.created_at.tzinfo is None
                    else metric.created_at.astimezone(UTC)
                )
                restricted_at = (
                    restriction.replace(tzinfo=UTC)
                    if restriction.tzinfo is None
                    else restriction.astimezone(UTC)
                )
                if created <= restricted_at:
                    yield ExtractionResult(exclusion=ExtractionExclusion.REVOKED_CONSENT)
                    continue
            exclusion = await _consent_exclusion(db, metric, as_of, versions)
            if exclusion is not None:
                yield ExtractionResult(exclusion=exclusion)
                continue
            if metric.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY:
                yield ExtractionResult(exclusion=ExclusionReason.UNSUPPORTED_TAXONOMY)
                continue
            if metric.feature_version is not None and metric.feature_version != FEATURE_VERSION:
                yield ExtractionResult(exclusion=ExtractionExclusion.INCOMPATIBLE_FEATURE_VERSION)
                continue
            if metric.feature_snapshot is None:
                reason: ExtractionExclusion | ExclusionReason = ExtractionExclusion.MISSING_SNAPSHOT
                if metric.feature_exclusion_reason == ExclusionReason.INVALID_CONTEXT:
                    reason = ExclusionReason.INVALID_CONTEXT
                elif metric.feature_exclusion_reason == ExclusionReason.INVALID_FEATURES:
                    reason = ExtractionExclusion.INVALID_SNAPSHOT
                elif metric.feature_exclusion_reason == ExclusionReason.UNSUPPORTED_TAXONOMY:
                    reason = ExclusionReason.UNSUPPORTED_TAXONOMY
                yield ExtractionResult(exclusion=reason)
                continue
            if metric.feature_version != FEATURE_VERSION:
                yield ExtractionResult(exclusion=ExtractionExclusion.INCOMPATIBLE_FEATURE_VERSION)
                continue
            features = validate_feature_snapshot(metric.feature_snapshot)
            if isinstance(features, ExcludedSample):
                yield ExtractionResult(exclusion=ExtractionExclusion.INVALID_SNAPSHOT)
                continue
            if intervention_id is None:
                yield ExtractionResult(exclusion=ExtractionExclusion.NO_INTERVENTION)
                continue
            if rating is None and status in (
                InterventionStatus.PENDING,
                InterventionStatus.POSTPONED,
            ):
                yield ExtractionResult(exclusion=ExtractionExclusion.NO_HUMAN_SIGNAL)
                continue
            label = derive_label(LabelSignals(status, rating, false_positive or False))
            if isinstance(label, ExcludedSample):
                yield ExtractionResult(exclusion=label.reason)
                continue
            row = CandidateRow(
                pseudonymizer.group_key(metric.profile_id),
                TrainingSample(features, label.is_divergent, DatasetMetadata()),
            )
            row.to_dict()
            yield ExtractionResult(row=row, subject_digest=subject_digest(metric.profile_id))
        if len(batch) < batch_size:
            return
