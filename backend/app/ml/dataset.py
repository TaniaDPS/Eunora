from dataclasses import dataclass
from datetime import datetime
from enum import StrEnum
from math import cos, isfinite, pi, sin
from typing import Final, Literal, Protocol
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import TypeAdapter, ValidationError

from app.domain.enums import (
    ConsentAction,
    ConsentType,
    DetectionContextType,
    FeedbackRating,
    InterventionStatus,
)
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY, ActivityCategory, CategoryTaxonomyVersion

DATASET_NAME: Final = "eunora-divergence-dataset"
DATASET_VERSION: Final = "eunora-divergence-dataset-v1"
FEATURE_VERSION: Final = "eunora-divergence-features-v1"
TARGET_NAME: Final = "is_divergent"
CATEGORICAL_FEATURES: Final = ("declared_category", "observed_category", "context_type")
INDICATOR_FEATURES: Final = ("categories_match", "opening_count_missing", "is_weekend")
NUMERIC_FEATURES: Final = (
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
FEATURE_NAMES: Final = CATEGORICAL_FEATURES + INDICATOR_FEATURES + NUMERIC_FEATURES
type FeatureValue = str | int | float
type BinaryLabel = Literal[0, 1]


class ExclusionReason(StrEnum):
    INSUFFICIENT_CONSENT = "insufficient_consent"
    INVALID_CONTEXT = "invalid_context"
    UNSUPPORTED_TAXONOMY = "unsupported_taxonomy"
    INVALID_FEATURES = "invalid_features"
    INVALID_LABEL_SIGNALS = "invalid_label_signals"
    AMBIGUOUS_LABEL = "ambiguous_label"
    CONFLICTING_USER_SIGNALS = "conflicting_user_signals"


@dataclass(frozen=True, slots=True)
class ExcludedSample:
    reason: ExclusionReason


@dataclass(frozen=True, slots=True)
class FeatureInput:
    declared_category: ActivityCategory | None
    observed_category: ActivityCategory
    context_type: DetectionContextType
    context_is_valid: bool
    category_taxonomy_version: str
    window_duration_seconds: int
    observed_duration_seconds: int
    planned_duration_seconds: int | None
    opening_count: int | None
    # Time features use the start of the observed window, never a response timestamp.
    window_start: datetime
    time_zone: str


@dataclass(frozen=True, slots=True)
class FeatureRecord:
    declared_category: ActivityCategory
    observed_category: ActivityCategory
    context_type: DetectionContextType
    categories_match: int
    opening_count_missing: int
    is_weekend: int
    window_duration_seconds: int
    observed_duration_seconds: int
    planned_duration_seconds: int
    opening_count: int
    observed_window_ratio: float
    observed_planned_ratio: float
    local_hour_sin: float
    local_hour_cos: float
    weekday_sin: float
    weekday_cos: float

    def to_dict(self) -> dict[str, FeatureValue]:
        # Explicit allowlist: adding metadata to a class must never export it as a feature.
        return {
            "declared_category": self.declared_category.value,
            "observed_category": self.observed_category.value,
            "context_type": self.context_type.value,
            "categories_match": self.categories_match,
            "opening_count_missing": self.opening_count_missing,
            "is_weekend": self.is_weekend,
            "window_duration_seconds": self.window_duration_seconds,
            "observed_duration_seconds": self.observed_duration_seconds,
            "planned_duration_seconds": self.planned_duration_seconds,
            "opening_count": self.opening_count,
            "observed_window_ratio": self.observed_window_ratio,
            "observed_planned_ratio": self.observed_planned_ratio,
            "local_hour_sin": self.local_hour_sin,
            "local_hour_cos": self.local_hour_cos,
            "weekday_sin": self.weekday_sin,
            "weekday_cos": self.weekday_cos,
        }


@dataclass(frozen=True, slots=True)
class LabelSignals:
    final_response: InterventionStatus | None = None
    feedback_rating: FeedbackRating | None = None
    false_positive: bool = False


@dataclass(frozen=True, slots=True)
class LabelResult:
    is_divergent: BinaryLabel


class ResolvedConsent(Protocol):
    # Accept the state already resolved by services.consents, without querying or importing it.
    @property
    def consent_type(self) -> ConsentType: ...

    @property
    def is_active(self) -> bool: ...

    @property
    def is_current(self) -> bool: ...

    @property
    def last_action(self) -> ConsentAction | None: ...

    @property
    def notice_version(self) -> str | None: ...

    @property
    def required_notice_version(self) -> str: ...


@dataclass(frozen=True, slots=True)
class DatasetMetadata:
    dataset_version: str = DATASET_VERSION
    category_taxonomy_version: CategoryTaxonomyVersion = CURRENT_CATEGORY_TAXONOMY


@dataclass(frozen=True, slots=True)
class TrainingSample:
    features: FeatureRecord
    is_divergent: BinaryLabel
    metadata: DatasetMetadata


def _nonnegative_integer(value: object) -> bool:
    if not isinstance(value, int) or isinstance(value, bool) or value < 0:
        return False
    try:
        return isfinite(value)
    except OverflowError:
        return False


def build_features(source: FeatureInput) -> FeatureRecord | ExcludedSample:
    if (
        source.context_is_valid is not True
        or not isinstance(source.context_type, DetectionContextType)
        or source.context_type
        not in {DetectionContextType.INTENTION, DetectionContextType.FOCUS_SESSION}
    ):
        return ExcludedSample(ExclusionReason.INVALID_CONTEXT)
    if source.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY:
        return ExcludedSample(ExclusionReason.UNSUPPORTED_TAXONOMY)
    if (
        not isinstance(source.declared_category, ActivityCategory)
        or source.declared_category == ActivityCategory.UNKNOWN
        or not isinstance(source.observed_category, ActivityCategory)
        or source.observed_category == ActivityCategory.UNKNOWN
        or not _nonnegative_integer(source.window_duration_seconds)
        or source.window_duration_seconds == 0
        or not _nonnegative_integer(source.observed_duration_seconds)
        or source.observed_duration_seconds > source.window_duration_seconds
        or source.planned_duration_seconds is None
        or not _nonnegative_integer(source.planned_duration_seconds)
        or source.planned_duration_seconds == 0
        or (source.opening_count is not None and not _nonnegative_integer(source.opening_count))
        or not isinstance(source.window_start, datetime)
        or source.window_start.tzinfo is None
        or source.window_start.utcoffset() is None
    ):
        return ExcludedSample(ExclusionReason.INVALID_FEATURES)
    try:
        local = source.window_start.astimezone(ZoneInfo(source.time_zone))
    except (ZoneInfoNotFoundError, ValueError, TypeError, OverflowError):
        return ExcludedSample(ExclusionReason.INVALID_FEATURES)

    hour = local.hour + local.minute / 60 + local.second / 3600 + local.microsecond / 3_600_000_000
    hour_angle = 2 * pi * hour / 24
    weekday_angle = 2 * pi * local.weekday() / 7
    return FeatureRecord(
        declared_category=source.declared_category,
        observed_category=source.observed_category,
        context_type=source.context_type,
        categories_match=int(source.declared_category == source.observed_category),
        opening_count_missing=int(source.opening_count is None),
        is_weekend=int(local.weekday() >= 5),
        window_duration_seconds=source.window_duration_seconds,
        observed_duration_seconds=source.observed_duration_seconds,
        planned_duration_seconds=source.planned_duration_seconds,
        opening_count=source.opening_count if source.opening_count is not None else 0,
        observed_window_ratio=source.observed_duration_seconds / source.window_duration_seconds,
        observed_planned_ratio=source.observed_duration_seconds / source.planned_duration_seconds,
        local_hour_sin=sin(hour_angle),
        local_hour_cos=cos(hour_angle),
        weekday_sin=sin(weekday_angle),
        weekday_cos=cos(weekday_angle),
    )


def derive_label(signals: LabelSignals) -> LabelResult | ExcludedSample:
    if (
        (
            signals.final_response is not None
            and not isinstance(signals.final_response, InterventionStatus)
        )
        or (
            signals.feedback_rating is not None
            and not isinstance(signals.feedback_rating, FeedbackRating)
        )
        or not isinstance(signals.false_positive, bool)
    ):
        return ExcludedSample(ExclusionReason.INVALID_LABEL_SIGNALS)
    # Useful + false_positive is a contradiction, not a negative-only label.
    positive = (
        signals.final_response == InterventionStatus.ACCEPTED
        or signals.feedback_rating == FeedbackRating.USEFUL
    )
    negative = (
        signals.final_response == InterventionStatus.INTENTIONAL_USE
        or signals.feedback_rating == FeedbackRating.INCORRECT
        or signals.false_positive
    )
    if positive and negative:
        return ExcludedSample(ExclusionReason.CONFLICTING_USER_SIGNALS)
    if positive:
        return LabelResult(1)
    if negative:
        return LabelResult(0)
    return ExcludedSample(ExclusionReason.AMBIGUOUS_LABEL)


def consent_allows_training(state: ResolvedConsent | None, expected_type: ConsentType) -> bool:
    return (
        state is not None
        and state.consent_type == expected_type
        and state.is_active is True
        and state.is_current is True
        and state.last_action == ConsentAction.GRANTED
        and bool(state.required_notice_version)
        and state.notice_version == state.required_notice_version
    )


def build_sample(
    source: FeatureInput,
    signals: LabelSignals,
    *,
    usage_metrics_consent: ResolvedConsent | None,
    model_training_consent: ResolvedConsent | None,
) -> TrainingSample | ExcludedSample:
    if not consent_allows_training(
        usage_metrics_consent, ConsentType.USAGE_METRICS_PROCESSING
    ) or not consent_allows_training(model_training_consent, ConsentType.MODEL_TRAINING):
        return ExcludedSample(ExclusionReason.INSUFFICIENT_CONSENT)
    features = build_features(source)
    if isinstance(features, ExcludedSample):
        return features
    label = derive_label(signals)
    if isinstance(label, ExcludedSample):
        return label
    return TrainingSample(features, label.is_divergent, DatasetMetadata())


_FEATURE_ADAPTER = TypeAdapter(FeatureRecord)
_INTEGER_FEATURES: Final = INDICATOR_FEATURES + (
    "window_duration_seconds",
    "observed_duration_seconds",
    "planned_duration_seconds",
    "opening_count",
)


def validate_feature_snapshot(snapshot: object) -> FeatureRecord | ExcludedSample:
    """Revalidate stored BE-S16 values without recreating a historical time zone.

    Check wire types before enum decoding: Pydantic's coercion must not turn
    strings, booleans or fractional counts into valid training features.
    Validation errors deliberately carry no stored values.
    """
    invalid = ExcludedSample(ExclusionReason.INVALID_FEATURES)
    if not isinstance(snapshot, dict) or set(snapshot) != set(FEATURE_NAMES):
        return invalid
    for name in FEATURE_NAMES:
        value = snapshot[name]
        expected = (
            str if name in CATEGORICAL_FEATURES else (int if name in _INTEGER_FEATURES else float)
        )
        if type(value) is not expected:
            return invalid
        if expected is not str:
            try:
                if not isfinite(value):
                    return invalid
            except OverflowError:
                return invalid
    try:
        record = _FEATURE_ADAPTER.validate_python(snapshot)
    except (ValidationError, ValueError, TypeError, OverflowError):
        return invalid
    if (
        record.declared_category == ActivityCategory.UNKNOWN
        or record.observed_category == ActivityCategory.UNKNOWN
        or record.context_type
        not in {DetectionContextType.INTENTION, DetectionContextType.FOCUS_SESSION}
        or any(snapshot[name] not in (0, 1) for name in INDICATOR_FEATURES)
        or record.categories_match != int(record.declared_category == record.observed_category)
        or record.window_duration_seconds <= 0
        or not 0 <= record.observed_duration_seconds <= record.window_duration_seconds
        or record.planned_duration_seconds <= 0
        or record.opening_count < 0
        or (record.opening_count_missing == 1 and record.opening_count != 0)
        or record.observed_window_ratio
        != record.observed_duration_seconds / record.window_duration_seconds
        or record.observed_planned_ratio
        != record.observed_duration_seconds / record.planned_duration_seconds
        or any(
            abs(snapshot[name]) > 1
            for name in ("local_hour_sin", "local_hour_cos", "weekday_sin", "weekday_cos")
        )
    ):
        return invalid
    return record
