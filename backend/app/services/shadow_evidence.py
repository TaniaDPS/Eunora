"""Consent and transactional capture for accumulated decisions."""

import json
import logging
from datetime import datetime, timedelta
from uuid import UUID

from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.domain.enums import ConsentAction, ConsentType, DetectionContextType
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml import accumulated
from app.ml.acceptance import utc
from app.ml.candidate import CandidateDataError
from app.models import AcceptanceShadow, ConsentEvent, Intervention, UsageMetric
from app.services.consents import latest_consent_event, usage_metrics_notice_versions
from app.services.usage_capture import focus_partition_rows, valid_focus_windows

logger = logging.getLogger(__name__)


async def authorized_notices(
    db: AsyncSession, profile_id: UUID, context: str, start: datetime, as_of: datetime
) -> tuple[str, str] | None:
    usage_versions = (
        (settings.usage_metrics_general_notice_version,)
        if context == "general_usage_v1"
        else usage_metrics_notice_versions()
    )
    verified = []
    for kind, versions in (
        (ConsentType.USAGE_METRICS_PROCESSING, usage_versions),
        (ConsentType.MODEL_TRAINING, (settings.model_training_notice_version,)),
    ):
        grant = await latest_consent_event(db, profile_id, kind, as_of=start)
        if (
            grant is None
            or grant.action != ConsentAction.GRANTED
            or grant.notice_version not in versions
        ):
            return None
        restricted = await db.scalar(
            select(ConsentEvent.id)
            .where(
                ConsentEvent.profile_id == profile_id,
                ConsentEvent.consent_type == kind,
                ConsentEvent.occurred_at >= start,
                ConsentEvent.occurred_at <= as_of,
                or_(
                    ConsentEvent.action != ConsentAction.GRANTED,
                    ConsentEvent.notice_version.not_in(versions),
                ),
            )
            .limit(1)
        )
        if restricted is not None:
            return None
        verified.append(grant.notice_version)
    return verified[0], verified[1]


async def capture_evidence(
    db: AsyncSession,
    intervention: Intervention,
    selected: accumulated.RuleEvidence,
    now: datetime,
    previous_interventions: int,
) -> bool:
    try:
        # The intervention has already flushed. Only optional evidence belongs to the savepoint.
        async with db.begin_nested():
            evidence = selected.snapshot(previous_interventions)
            oldest = min(row.end for row in evidence.windows)
            if oldest < now - timedelta(days=90):
                return False
            notices = await authorized_notices(
                db,
                intervention.profile_id,
                evidence.context_type,
                min(row.start for row in evidence.windows),
                now,
            )
            if notices is None:
                return False
            accumulated.feature_values(evidence.predictors())
            db.add(
                AcceptanceShadow(
                    intervention_id=intervention.id,
                    profile_id=intervention.profile_id,
                    context_type=evidence.context_type,
                    evidence_version=accumulated.EVIDENCE_VERSION,
                    feature_version=accumulated.FEATURE_VERSION,
                    taxonomy_version=CURRENT_CATEGORY_TAXONOMY.value,
                    usage_notice_version=notices[0],
                    training_notice_version=notices[1],
                    captured_at=now,
                    oldest_window_end=oldest,
                    evidence=evidence.model_dump(mode="json"),
                )
            )
            await db.flush()
    except Exception:
        logger.warning("Acceptance shadow evidence could not be saved")
        return False
    return True


async def authorized_evidence(
    db: AsyncSession, shadow: AcceptanceShadow, as_of: datetime
) -> accumulated.DecisionEvidence | None:
    if (
        shadow.evidence_version != accumulated.EVIDENCE_VERSION
        or shadow.feature_version != accumulated.FEATURE_VERSION
        or shadow.taxonomy_version != CURRENT_CATEGORY_TAXONOMY.value
        or utc(shadow.oldest_window_end) < as_of - timedelta(days=90)
        or utc(shadow.captured_at) > as_of
    ):
        return None
    try:
        evidence = accumulated.DecisionEvidence.model_validate_json(json.dumps(shadow.evidence))
        accumulated.feature_values(evidence.predictors())
    except (CandidateDataError, ValueError, TypeError):
        return None
    if (
        evidence.context_type != shadow.context_type
        or evidence.end > utc(shadow.captured_at)
        or min(row.end for row in evidence.windows) != utc(shadow.oldest_window_end)
    ):
        return None
    notices = await authorized_notices(
        db, shadow.profile_id, evidence.context_type, min(r.start for r in evidence.windows), as_of
    )
    if notices != (shadow.usage_notice_version, shadow.training_notice_version):
        return None
    if evidence.context_type == "focus_session":
        # A late category could corrupt a partition after a historical snapshot
        # was captured. Keep the snapshot, but verify its windows before use.
        focus_id = await db.scalar(
            select(UsageMetric.focus_session_id)
            .join(Intervention, Intervention.usage_metric_id == UsageMetric.id)
            .where(
                Intervention.id == shadow.intervention_id,
                Intervention.profile_id == shadow.profile_id,
                UsageMetric.profile_id == shadow.profile_id,
                UsageMetric.context_type == DetectionContextType.FOCUS_SESSION,
                UsageMetric.category_taxonomy_version == shadow.taxonomy_version,
            )
        )
        if focus_id is None:
            return None
        windows = {(row.start, row.end) for row in evidence.windows}
        partition = await focus_partition_rows(
            db,
            shadow.profile_id,
            focus_id,
            shadow.taxonomy_version,
            (min(start for start, _ in windows), evidence.end),
        )
        if not windows.issubset(valid_focus_windows(partition)):
            return None
    return evidence
