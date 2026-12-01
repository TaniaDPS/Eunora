"""In-memory synthetic builders shared by BE-S19 unit/PostgreSQL tests."""

from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from uuid import uuid4

from app.domain.enums import ConsentAction, ConsentType, InterventionStatus
from app.ml.dataset import FEATURE_VERSION, FeatureRecord, build_features
from app.models import AnonymousProfile, ConsentEvent, Intervention, UsageMetric
from app.services.consents import current_notice_version
from tests.test_ml_dataset import feature_input

AS_OF = datetime(2026, 10, 25, 12, tzinfo=UTC)
CAPTURED = AS_OF - timedelta(hours=1)


def candidate_entities(*, metric_id=None, profile=None):
    profile = profile or AnonymousProfile(id=uuid4())
    features = build_features(feature_input(opening_count=None))
    assert isinstance(features, FeatureRecord)
    metric = UsageMetric(
        id=metric_id or uuid4(),
        client_metric_id=uuid4(),
        profile_id=profile.id,
        context_type=features.context_type,
        declared_category=features.declared_category.value,
        observed_category=features.observed_category.value,
        category_taxonomy_version="categories-provisional-v1",
        window_start=CAPTURED - timedelta(minutes=20),
        window_end=CAPTURED,
        window_duration_seconds=1200,
        observed_duration_seconds=600,
        planned_duration_seconds=3600,
        opening_count=None,
        payload_fingerprint="synthetic-fingerprint",
        strategy_name="rules",
        strategy_version="rules-test",
        divergence_detected=False,
        detection_score=0.1234,
        detection_reason="synthetic-reason",
        created_at=CAPTURED,
        feature_version=FEATURE_VERSION,
        feature_snapshot=features.to_dict(),
    )
    intervention = Intervention(
        id=uuid4(),
        profile_id=profile.id,
        usage_metric_id=metric.id,
        strategy_name="rules",
        strategy_version="rules-test",
        score=0.1234,
        reason_code="synthetic-reason",
        message="synthetic-private-text",
        explanation="synthetic-explanation",
        status=InterventionStatus.ACCEPTED,
        generated_at=CAPTURED,
        responded_at=CAPTURED + timedelta(minutes=1),
    )
    consents = [
        ConsentEvent(
            id=uuid4(),
            profile_id=profile.id,
            consent_type=kind,
            action=ConsentAction.GRANTED,
            notice_version=current_notice_version(kind),
            occurred_at=CAPTURED - timedelta(days=1),
        )
        for kind in (ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING)
    ]
    return SimpleNamespace(
        profile=profile, metric=metric, intervention=intervention, consents=consents
    )
