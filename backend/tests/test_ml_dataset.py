import math
from dataclasses import FrozenInstanceError, asdict, fields, replace
from datetime import UTC, datetime, timedelta, timezone
from itertools import product

import pytest

from app.domain.enums import (
    ConsentAction,
    ConsentType,
    DetectionContextType,
    FeedbackRating,
    InterventionStatus,
)
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY, ActivityCategory
from app.ml.dataset import (
    CATEGORICAL_FEATURES,
    DATASET_NAME,
    DATASET_VERSION,
    FEATURE_NAMES,
    INDICATOR_FEATURES,
    NUMERIC_FEATURES,
    TARGET_NAME,
    BinaryLabel,
    ExcludedSample,
    ExclusionReason,
    FeatureInput,
    FeatureRecord,
    LabelResult,
    LabelSignals,
    TrainingSample,
    build_features,
    build_sample,
    derive_label,
)
from app.schemas.mvp import ConsentStateRead
from app.services.detection import DetectionInput, RuleBasedDetectionStrategy

EXPECTED_FEATURES = (
    "declared_category",
    "observed_category",
    "context_type",
    "categories_match",
    "opening_count_missing",
    "is_weekend",
    "window_duration_seconds",
    "observed_duration_seconds",
    "planned_duration_seconds",
    "opening_count",
    "observed_window_ratio",
    "observed_planned_ratio",
    "local_hour_sin",
    "local_hour_cos",
    "weekday_sin",
    "weekday_cos",
)


def feature_input(**changes: object) -> FeatureInput:
    return replace(
        FeatureInput(
            declared_category=ActivityCategory.STUDY,
            observed_category=ActivityCategory.SOCIAL,
            context_type=DetectionContextType.INTENTION,
            context_is_valid=True,
            category_taxonomy_version=CURRENT_CATEGORY_TAXONOMY,
            window_duration_seconds=1200,
            observed_duration_seconds=600,
            planned_duration_seconds=3600,
            opening_count=4,
            window_start=datetime(2026, 10, 23, 22, tzinfo=UTC),
            time_zone="UTC",
        ),
        **changes,
    )


def consent(expected_type: ConsentType, **changes: object) -> ConsentStateRead:
    version = {
        ConsentType.USAGE_METRICS_PROCESSING: "metrics-current",
        ConsentType.MODEL_TRAINING: "training-current",
    }[expected_type]
    values: dict[str, object] = {
        "consent_type": expected_type,
        "is_active": True,
        "is_current": True,
        "last_action": ConsentAction.GRANTED,
        "notice_version": version,
        "required_notice_version": version,
        "occurred_at": None,
    }
    return ConsentStateRead.model_validate(values | changes)


def sample(
    source: FeatureInput | None = None, signals: LabelSignals | None = None
) -> TrainingSample | ExcludedSample:
    return build_sample(
        source or feature_input(),
        signals or LabelSignals(final_response=InterventionStatus.ACCEPTED),
        usage_metrics_consent=consent(ConsentType.USAGE_METRICS_PROCESSING),
        model_training_consent=consent(ConsentType.MODEL_TRAINING),
    )


def test_contract_and_model_record_have_a_stable_order_and_separate_metadata() -> None:
    result = sample()
    assert isinstance(result, TrainingSample)
    record = result.features.to_dict()
    assert DATASET_NAME == "eunora-divergence-dataset"
    assert DATASET_VERSION == "eunora-divergence-dataset-v1"
    assert TARGET_NAME == "is_divergent"
    assert FEATURE_NAMES == EXPECTED_FEATURES
    assert CATEGORICAL_FEATURES == EXPECTED_FEATURES[:3]
    assert INDICATOR_FEATURES == EXPECTED_FEATURES[3:6]
    assert NUMERIC_FEATURES == EXPECTED_FEATURES[6:]
    assert tuple(record) == EXPECTED_FEATURES
    assert tuple(field.name for field in fields(result.features)) == EXPECTED_FEATURES
    assert result.metadata.dataset_version == DATASET_VERSION
    assert result.metadata.category_taxonomy_version == CURRENT_CATEGORY_TAXONOMY
    assert set(asdict(result)) == {"features", "is_divergent", "metadata"}
    assert result.is_divergent == 1
    assert "category_taxonomy_version" not in record
    assert TARGET_NAME not in record


def test_feature_values_and_ratios_are_built_from_available_aggregates() -> None:
    result = build_features(feature_input())
    assert isinstance(result, FeatureRecord)
    record = result.to_dict()
    assert record["declared_category"] == "study"
    assert record["observed_category"] == "social"
    assert record["context_type"] == "intention"
    assert record["categories_match"] == 0
    assert record["opening_count_missing"] == 0
    assert record["is_weekend"] == 0
    assert record["window_duration_seconds"] == 1200
    assert record["observed_duration_seconds"] == 600
    assert record["planned_duration_seconds"] == 3600
    assert record["opening_count"] == 4
    assert record["observed_window_ratio"] == 0.5
    assert record["observed_planned_ratio"] == pytest.approx(1 / 6)
    assert result.declared_category is ActivityCategory.STUDY
    assert result.observed_category is ActivityCategory.SOCIAL
    assert result.context_type is DetectionContextType.INTENTION


@pytest.mark.parametrize(
    "context", [DetectionContextType.INTENTION, DetectionContextType.FOCUS_SESSION]
)
@pytest.mark.parametrize(
    "category", [category for category in ActivityCategory if category != ActivityCategory.UNKNOWN]
)
def test_all_known_categories_and_both_supported_contexts(context, category) -> None:
    result = sample(
        feature_input(context_type=context, declared_category=category, observed_category=category)
    )
    assert isinstance(result, TrainingSample)
    assert result.features.categories_match == 1
    assert result.features.to_dict()["declared_category"] == category.value
    assert result.features.to_dict()["observed_category"] == category.value
    assert result.features.to_dict()["context_type"] == context.value


@pytest.mark.parametrize(
    "opening_count, expected_count, missing", [(None, 0, 1), (0, 0, 0), (5, 5, 0)]
)
def test_missing_opening_count_has_a_stable_numeric_value_and_indicator(
    opening_count, expected_count, missing
) -> None:
    result = build_features(feature_input(opening_count=opening_count))
    assert isinstance(result, FeatureRecord)
    assert result.opening_count == expected_count
    assert result.opening_count_missing == missing


def test_zero_observed_duration_and_ratio_over_one_for_shorter_plan_are_valid() -> None:
    zero = build_features(feature_input(observed_duration_seconds=0))
    assert isinstance(zero, FeatureRecord)
    assert zero.observed_window_ratio == zero.observed_planned_ratio == 0
    short_plan = build_features(feature_input(planned_duration_seconds=300))
    assert isinstance(short_plan, FeatureRecord)
    assert short_plan.observed_planned_ratio == 2
    full_window = build_features(feature_input(observed_duration_seconds=1200))
    assert isinstance(full_window, FeatureRecord)
    assert full_window.observed_window_ratio == 1


def test_iana_zone_uses_local_hour_and_local_weekday_without_exporting_them() -> None:
    result = build_features(feature_input(time_zone="Asia/Tokyo"))
    assert isinstance(result, FeatureRecord)
    # Friday 22:00 UTC is Saturday 07:00 in Tokyo.
    assert result.local_hour_sin == pytest.approx(math.sin(2 * math.pi * 7 / 24))
    assert result.local_hour_cos == pytest.approx(math.cos(2 * math.pi * 7 / 24))
    assert result.weekday_sin == pytest.approx(math.sin(2 * math.pi * 5 / 7))
    assert result.weekday_cos == pytest.approx(math.cos(2 * math.pi * 5 / 7))
    assert result.is_weekend == 1
    record = result.to_dict()
    assert "Asia/Tokyo" not in record.values()
    assert not any(isinstance(value, datetime) for value in record.values())


@pytest.mark.parametrize("day", range(7))
@pytest.mark.parametrize("hour", [0, 6, 12, 18, 23])
def test_cycles_are_finite_and_weekend_uses_the_local_calendar(day: int, hour: int) -> None:
    start = datetime(2026, 10, 19, hour, 30, tzinfo=UTC) + timedelta(days=day)
    result = build_features(feature_input(window_start=start))
    assert isinstance(result, FeatureRecord)
    assert result.local_hour_sin == pytest.approx(math.sin(2 * math.pi * (hour + 0.5) / 24))
    assert result.local_hour_cos == pytest.approx(math.cos(2 * math.pi * (hour + 0.5) / 24))
    assert result.weekday_sin == pytest.approx(math.sin(2 * math.pi * day / 7))
    assert result.weekday_cos == pytest.approx(math.cos(2 * math.pi * day / 7))
    assert result.is_weekend == int(day >= 5)
    assert result.local_hour_sin**2 + result.local_hour_cos**2 == pytest.approx(1)
    assert result.weekday_sin**2 + result.weekday_cos**2 == pytest.approx(1)
    assert all(
        math.isfinite(value)
        for value in result.to_dict().values()
        if isinstance(value, (int, float))
    )


@pytest.mark.parametrize(
    "changes",
    [
        {"declared_category": None},
        {"declared_category": ActivityCategory.UNKNOWN},
        {"observed_category": ActivityCategory.UNKNOWN},
        {"declared_category": "PRIVATE_CATEGORY"},
        {"observed_category": "PRIVATE_CATEGORY"},
        {"window_duration_seconds": 0},
        {"window_duration_seconds": -1},
        {"window_duration_seconds": None},
        {"window_duration_seconds": 1.5},
        {"window_duration_seconds": True},
        {"observed_duration_seconds": -1},
        {"observed_duration_seconds": 1201},
        {"observed_duration_seconds": None},
        {"observed_duration_seconds": float("nan")},
        {"observed_duration_seconds": float("inf")},
        {"planned_duration_seconds": None},
        {"planned_duration_seconds": 0},
        {"planned_duration_seconds": -1},
        {"planned_duration_seconds": float("inf")},
        {"planned_duration_seconds": True},
        {"opening_count": -1},
        {"opening_count": 1.5},
        {"opening_count": "PRIVATE_COUNT"},
        {"opening_count": float("nan")},
        {"opening_count": False},
        {"opening_count": 10**1000},
        {"window_duration_seconds": 10**1000},
        {"observed_duration_seconds": 10**1000},
        {"planned_duration_seconds": 10**1000},
        {"window_start": None},
        {"window_start": datetime(2026, 1, 1)},
        {"window_start": "PRIVATE_TIME"},
        {"time_zone": "Invalid/Zone"},
        {"time_zone": "../private"},
        {"time_zone": "/private"},
        {"time_zone": None},
        {"time_zone": ""},
    ],
)
def test_invalid_or_incomplete_features_are_explicitly_excluded(changes) -> None:
    source = feature_input(**changes)
    expected = ExcludedSample(ExclusionReason.INVALID_FEATURES)
    assert build_features(source) == expected
    assert sample(source) == expected


@pytest.mark.parametrize(
    "changes",
    [
        {"context_type": DetectionContextType.NONE},
        {"context_type": "private-context"},
        {"context_type": None},
        {"context_is_valid": False},
        {"context_is_valid": None},
        {"context_is_valid": "true"},
    ],
)
def test_invalid_contexts_never_produce_features_or_samples(changes) -> None:
    source = feature_input(**changes)
    expected = ExcludedSample(ExclusionReason.INVALID_CONTEXT)
    assert build_features(source) == expected
    assert sample(source) == expected


@pytest.mark.parametrize("taxonomy", ["categories-v2", "", None])
def test_only_current_taxonomy_is_supported(taxonomy) -> None:
    source = feature_input(category_taxonomy_version=taxonomy)
    expected = ExcludedSample(ExclusionReason.UNSUPPORTED_TAXONOMY)
    assert build_features(source) == expected
    assert sample(source) == expected


@pytest.mark.parametrize(
    "which", [ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING]
)
@pytest.mark.parametrize(
    "changes",
    [
        None,
        {"is_active": False},
        {"is_current": False},
        {"last_action": ConsentAction.REVOKED},
        {"last_action": ConsentAction.ACKNOWLEDGED},
        {"last_action": None},
        {"notice_version": None},
        {"notice_version": "old"},
        {"notice_version": "future"},
        {"required_notice_version": ""},
        {"is_current": False, "is_active": False, "notice_version": "old"},
        {"consent_type": ConsentType.PRIVACY_NOTICE},
    ],
)
def test_missing_revoked_stale_or_inconsistent_consent_excludes_samples(which, changes) -> None:
    states = {
        kind: consent(kind)
        for kind in (ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING)
    }
    states[which] = consent(which, **changes) if changes is not None else None
    assert build_sample(
        feature_input(),
        LabelSignals(final_response=InterventionStatus.ACCEPTED),
        usage_metrics_consent=states[ConsentType.USAGE_METRICS_PROCESSING],
        model_training_consent=states[ConsentType.MODEL_TRAINING],
    ) == ExcludedSample(ExclusionReason.INSUFFICIENT_CONSENT)


def test_consent_types_are_not_interchangeable_and_versions_can_advance_without_global_state() -> (
    None
):
    metrics = consent(
        ConsentType.USAGE_METRICS_PROCESSING,
        notice_version="metrics-next",
        required_notice_version="metrics-next",
    )
    training = consent(
        ConsentType.MODEL_TRAINING,
        notice_version="training-next",
        required_notice_version="training-next",
    )
    inputs = feature_input(), LabelSignals(final_response=InterventionStatus.ACCEPTED)
    result = build_sample(*inputs, usage_metrics_consent=metrics, model_training_consent=training)
    assert isinstance(result, TrainingSample)
    assert build_sample(
        *inputs, usage_metrics_consent=training, model_training_consent=metrics
    ) == ExcludedSample(ExclusionReason.INSUFFICIENT_CONSENT)
    assert "metrics-next" not in result.features.to_dict().values()
    assert "training-next" not in result.features.to_dict().values()


# Truth table columns: (no feedback, not_useful, useful, incorrect), each false/true FP.
A = ExclusionReason.AMBIGUOUS_LABEL
C = ExclusionReason.CONFLICTING_USER_SIGNALS
LABEL_ROWS: dict[InterventionStatus | None, tuple[BinaryLabel | ExclusionReason, ...]] = {
    None: (A, 0, A, 0, 1, C, 0, 0),
    InterventionStatus.PENDING: (A, 0, A, 0, 1, C, 0, 0),
    InterventionStatus.POSTPONED: (A, 0, A, 0, 1, C, 0, 0),
    InterventionStatus.DISMISSED: (A, 0, A, 0, 1, C, 0, 0),
    InterventionStatus.REJECTED: (A, 0, A, 0, 1, C, 0, 0),
    InterventionStatus.ACCEPTED: (1, C, 1, C, 1, C, C, C),
    InterventionStatus.INTENTIONAL_USE: (0, 0, 0, 0, C, C, 0, 0),
}


@pytest.mark.parametrize(
    "response, rating, false_positive, expected",
    [
        (response, rating, fp, row[index])
        for response, row in LABEL_ROWS.items()
        for index, (rating, fp) in enumerate(
            product(
                (None, FeedbackRating.NOT_USEFUL, FeedbackRating.USEFUL, FeedbackRating.INCORRECT),
                (False, True),
            )
        )
    ],
)
def test_all_human_signal_combinations_and_sample_exclusions(
    response, rating, false_positive, expected
) -> None:
    signals = LabelSignals(response, rating, false_positive)
    result = sample(signals=signals)
    if isinstance(expected, ExclusionReason):
        assert derive_label(signals) == ExcludedSample(expected)
        assert result == ExcludedSample(expected)
    else:
        assert derive_label(signals) == LabelResult(expected)
        assert isinstance(result, TrainingSample)
        assert result.is_divergent == expected


@pytest.mark.parametrize(
    "signals",
    [
        LabelSignals(final_response="PRIVATE_RESPONSE"),
        LabelSignals(feedback_rating="PRIVATE_FEEDBACK"),
        LabelSignals(false_positive="false"),
        LabelSignals(false_positive=None),
    ],
)
def test_malformed_label_signals_are_not_silently_mapped_to_labels(signals) -> None:
    expected = ExcludedSample(ExclusionReason.INVALID_LABEL_SIGNALS)
    assert derive_label(signals) == expected
    assert sample(signals=signals) == expected


@pytest.mark.parametrize("matching", [False, True])
def test_rules_v11_decisions_are_never_the_human_target(matching: bool) -> None:
    source = feature_input(
        observed_category=ActivityCategory.STUDY if matching else ActivityCategory.SOCIAL
    )
    strategy = RuleBasedDetectionStrategy(
        name="rules",
        version="rules-v1.1",
        minimum_off_task_seconds=300,
        window_share_threshold=0.2,
        planned_share_threshold=0.2,
        minimum_openings=3,
    )
    decision = strategy.evaluate(
        DetectionInput(
            declared_category=source.declared_category,
            observed_category=source.observed_category,
            context_type=source.context_type,
            context_is_valid=source.context_is_valid,
            category_taxonomy_version=CURRENT_CATEGORY_TAXONOMY,
            window_duration_seconds=source.window_duration_seconds,
            observed_duration_seconds=source.observed_duration_seconds,
            planned_duration_seconds=source.planned_duration_seconds,
            opening_count=source.opening_count,
        )
    )
    response = InterventionStatus.ACCEPTED if matching else InterventionStatus.INTENTIONAL_USE
    result = sample(source, LabelSignals(final_response=response))
    assert isinstance(result, TrainingSample)
    assert decision.should_intervene is not bool(result.is_divergent)
    assert sample(source, LabelSignals()) == ExcludedSample(ExclusionReason.AMBIGUOUS_LABEL)


FORBIDDEN_FIELDS = (
    "profile_id",
    "session_id",
    "intention_id",
    "focus_session_id",
    "usage_metric_id",
    "intervention_id",
    "client_metric_id",
    "client_response_id",
    "token",
    "token_hash",
    "payload_fingerprint",
    "email",
    "app_content",
    "user_text",
    "message",
    "explanation",
    "http_body",
    "request_id",
    "timestamp",
    "time_zone",
    "window_start",
    "consent_type",
    "notice_version",
    "is_active",
    "final_response",
    "feedback_rating",
    "false_positive",
    "divergence_detected",
    "detection_score",
    "detection_reason",
    "strategy_name",
    "strategy_version",
)


def test_model_record_never_contains_identifiers_secrets_text_time_consent_or_label_signals() -> (
    None
):
    accepted = sample(signals=LabelSignals(final_response=InterventionStatus.ACCEPTED))
    corrected = sample(
        signals=LabelSignals(feedback_rating=FeedbackRating.INCORRECT, false_positive=True)
    )
    assert isinstance(accepted, TrainingSample) and isinstance(corrected, TrainingSample)
    assert accepted.is_divergent != corrected.is_divergent
    assert accepted.features.to_dict() == corrected.features.to_dict()
    record = accepted.features.to_dict()
    assert set(record) == set(EXPECTED_FEATURES)
    assert not set(FORBIDDEN_FIELDS).intersection(record)
    assert {name for name, value in record.items() if isinstance(value, str)} == set(
        CATEGORICAL_FEATURES
    )
    assert set(record[name] for name in CATEGORICAL_FEATURES) == {"study", "social", "intention"}
    assert all(
        isinstance(record[name], (int, float)) for name in (*INDICATOR_FEATURES, *NUMERIC_FEATURES)
    )


@pytest.mark.parametrize(
    "field",
    [
        field
        for field in FORBIDDEN_FIELDS
        if field not in {"window_start", "time_zone", "context_type"}
    ],
)
def test_unlisted_sensitive_inputs_are_rejected_instead_of_forwarded(field: str) -> None:
    with pytest.raises(TypeError):
        FeatureInput(**(asdict(feature_input()) | {field: "PRIVATE_SYNTHETIC_TEST_VALUE"}))


def test_construction_is_deterministic_immutable_and_does_not_share_exported_dicts() -> None:
    source = feature_input()
    first, second = sample(source), sample(source)
    assert first == second
    assert isinstance(first, TrainingSample) and isinstance(second, TrainingSample)
    record = first.features.to_dict()
    record["declared_category"] = "PRIVATE_SYNTHETIC_TEST_VALUE"
    assert first.features.to_dict() == second.features.to_dict()
    with pytest.raises(FrozenInstanceError):
        first.features.categories_match = 1
    equivalent_time = source.window_start.astimezone(timezone(timedelta(hours=9)))
    assert sample(replace(source, window_start=equivalent_time)) == first
