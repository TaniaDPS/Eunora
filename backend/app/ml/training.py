"""Offline BE-S17 training; synthetic metrics never establish production readiness.

Only BE-S16 TrainingSample instances are accepted. Consent and label provenance
remain the responsibility of BE-S16; owner keys are used only for partitioning.
No data, owner keys or fitted estimators are persisted by this module.
"""

from collections.abc import Sequence
from dataclasses import dataclass, field
from math import isfinite
from statistics import fmean, pstdev
from typing import Final, Literal
from warnings import catch_warnings, simplefilter

# scikit-learn does not ship typing metadata; keep ignores local to its imports.
from sklearn.compose import ColumnTransformer  # type: ignore[import-untyped]
from sklearn.dummy import DummyClassifier  # type: ignore[import-untyped]
from sklearn.ensemble import RandomForestClassifier  # type: ignore[import-untyped]
from sklearn.exceptions import ConvergenceWarning  # type: ignore[import-untyped]
from sklearn.linear_model import LogisticRegression  # type: ignore[import-untyped]
from sklearn.metrics import (  # type: ignore[import-untyped]
    accuracy_score,
    confusion_matrix,
    precision_recall_fscore_support,
    roc_auc_score,
)
from sklearn.model_selection import (  # type: ignore[import-untyped]
    GroupShuffleSplit,
    StratifiedGroupKFold,
)
from sklearn.pipeline import Pipeline  # type: ignore[import-untyped]
from sklearn.preprocessing import OneHotEncoder, StandardScaler  # type: ignore[import-untyped]

from app.domain.enums import DetectionContextType
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY, ActivityCategory
from app.ml import accumulated
from app.ml.dataset import (
    CATEGORICAL_FEATURES,
    DATASET_NAME,
    DATASET_VERSION,
    FEATURE_NAMES,
    INDICATOR_FEATURES,
    NUMERIC_FEATURES,
    BinaryLabel,
    DatasetMetadata,
    FeatureRecord,
    FeatureValue,
    TrainingSample,
)

type ModelName = Literal["random_forest", "logistic_regression", "majority_class"]
type FeatureRow = tuple[FeatureValue, ...]


class TrainingDataError(ValueError):
    """Controlled input, partitioning or fitting error with no sample contents."""


@dataclass(frozen=True, slots=True)
class GroupedTrainingSample:
    sample: TrainingSample
    group_key: str = field(repr=False)


@dataclass(frozen=True, slots=True)
class TrainingConfig:
    random_state: int = 42
    holdout_fraction: float = 0.2
    n_splits: int = 5
    threshold: float = 0.5
    max_split_attempts: int = 64
    rf_n_estimators: int = 128
    rf_max_depth: int | None = 8
    rf_min_samples_leaf: int = 2
    rf_max_features: Literal["sqrt", "log2"] = "sqrt"
    rf_class_weight: Literal["balanced_subsample"] = "balanced_subsample"
    rf_n_jobs: int = 1
    lr_c: float = 1.0
    lr_max_iter: int = 2000
    lr_tol: float = 1e-4
    lr_solver: Literal["lbfgs"] = "lbfgs"
    lr_class_weight: Literal["balanced"] = "balanced"

    def __post_init__(self) -> None:
        positive_integers = (
            self.max_split_attempts,
            self.rf_n_estimators,
            self.rf_min_samples_leaf,
            self.lr_max_iter,
        )
        if (
            type(self.random_state) is not int
            or not 0 <= self.random_state < 2**32
            or type(self.n_splits) is not int
            or self.n_splits < 2
            or any(type(value) is not int or value < 1 for value in positive_integers)
            or (
                self.rf_max_depth is not None
                and (type(self.rf_max_depth) is not int or self.rf_max_depth < 1)
            )
            or type(self.rf_n_jobs) is not int
            or self.rf_n_jobs == 0
            or self.rf_n_jobs < -1
            or self.rf_max_features not in ("sqrt", "log2")
            or self.rf_class_weight != "balanced_subsample"
            or self.lr_class_weight != "balanced"
            or self.lr_solver != "lbfgs"
        ):
            raise TrainingDataError("Invalid training configuration.")
        numbers = (self.holdout_fraction, self.threshold, self.lr_c, self.lr_tol)
        try:
            valid_numbers = all(
                type(value) in (int, float) and isfinite(value) for value in numbers
            )
        except OverflowError:
            valid_numbers = False
        if (
            not valid_numbers
            or not 0 < self.holdout_fraction < 1
            or self.threshold != 0.5
            or self.lr_c <= 0
            or self.lr_tol <= 0
        ):
            raise TrainingDataError("Invalid training configuration.")


DEFAULT_TRAINING_CONFIG: Final = TrainingConfig()


@dataclass(frozen=True, slots=True)
class TrainingMatrix:
    feature_names: tuple[str, ...]
    rows: tuple[FeatureRow, ...] = field(repr=False)
    labels: tuple[BinaryLabel, ...] = field(repr=False)


@dataclass(frozen=True, slots=True)
class GroupFold:
    # Positions refer to the original input, never to owner identifiers.
    train_indices: tuple[int, ...]
    validation_indices: tuple[int, ...]


@dataclass(frozen=True, slots=True)
class SplitPlan:
    train_indices: tuple[int, ...]
    holdout_indices: tuple[int, ...]
    folds: tuple[GroupFold, ...]


@dataclass(frozen=True, slots=True)
class ConfusionMatrix:
    tn: int
    fp: int
    fn: int
    tp: int


@dataclass(frozen=True, slots=True)
class ModelMetrics:
    accuracy: float
    precision: float
    recall: float
    f1: float
    roc_auc: float


@dataclass(frozen=True, slots=True)
class CrossValidationMetrics:
    folds: tuple[ModelMetrics, ...]
    mean: ModelMetrics
    std: ModelMetrics


@dataclass(frozen=True, slots=True)
class FeatureImportance:
    feature_name: str
    value: float


@dataclass(frozen=True, slots=True)
class ModelEvaluation:
    model_name: ModelName
    cross_validation: CrossValidationMetrics
    holdout: ModelMetrics
    confusion_matrix: ConfusionMatrix
    feature_importances: tuple[FeatureImportance, ...] = ()
    coefficients: tuple[FeatureImportance, ...] = ()


@dataclass(frozen=True, slots=True)
class ClassCounts:
    negative: int
    positive: int


@dataclass(frozen=True, slots=True)
class ClassDistribution:
    total: ClassCounts
    training: ClassCounts
    holdout: ClassCounts


@dataclass(frozen=True, slots=True)
class TrainingWarning:
    code: str
    message: str


BASELINE_WARNING: Final = TrainingWarning(
    code="baseline_outperforms_random_forest",
    message=(
        "Logistic Regression exceeds Random Forest by holdout F1, then ROC-AUC. "
        "Review data, features and hyperparameters using training data only. "
        "Random Forest remains the official model."
    ),
)


@dataclass(frozen=True, slots=True)
class TrainingReport:
    config: TrainingConfig
    dataset_name: str
    dataset_version: str
    category_taxonomy_version: str
    random_state: int
    n_splits: int
    threshold: float
    total_samples: int
    training_samples: int
    holdout_samples: int
    total_groups: int
    training_groups: int
    holdout_groups: int
    class_distribution: ClassDistribution
    random_forest: ModelEvaluation
    baseline: ModelEvaluation
    baseline_outperforms: bool
    warnings: tuple[TrainingWarning, ...]
    official_model: Literal["random_forest"] = "random_forest"
    population_scope: Literal["labeled_intervention_candidates"] = "labeled_intervention_candidates"


@dataclass(frozen=True, slots=True)
class TrainingResult:
    report: TrainingReport
    # Frozen result envelope; the sklearn estimator itself has a mutable API.
    official_pipeline: Pipeline = field(repr=False, compare=False)


def build_training_matrix(samples: Sequence[GroupedTrainingSample]) -> TrainingMatrix:
    """Build only the ordered BE-S16 allowlist; owner information is never a column."""
    if not samples:
        raise TrainingDataError("Training requires nonempty samples.")
    rows: list[FeatureRow] = []
    labels: list[BinaryLabel] = []
    known_categories = {
        value.value for value in ActivityCategory if value != ActivityCategory.UNKNOWN
    }
    known_contexts = {
        DetectionContextType.INTENTION.value,
        DetectionContextType.FOCUS_SESSION.value,
    }
    for grouped in samples:
        if (
            not isinstance(grouped, GroupedTrainingSample)
            or not isinstance(grouped.sample, TrainingSample)
            or not isinstance(grouped.group_key, str)
            or not grouped.group_key.strip()
        ):
            raise TrainingDataError("Invalid grouped training sample.")
        sample = grouped.sample
        if (
            not isinstance(sample.metadata, DatasetMetadata)
            or sample.metadata.dataset_version != DATASET_VERSION
            or sample.metadata.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY
        ):
            raise TrainingDataError("Incompatible dataset version or category taxonomy.")
        if type(sample.is_divergent) is not int or sample.is_divergent not in (0, 1):
            raise TrainingDataError("Labels must be exactly binary integers.")
        if not isinstance(sample.features, FeatureRecord):
            raise TrainingDataError("Features must follow the BE-S16 contract.")
        try:
            values = sample.features.to_dict()
        except (AttributeError, TypeError, ValueError, OverflowError):
            raise TrainingDataError("Invalid BE-S16 feature record.") from None
        if not isinstance(values, dict) or set(values) != set(FEATURE_NAMES):
            raise TrainingDataError("Features must match the BE-S16 allowlist exactly.")
        if (
            any(not isinstance(values[name], str) for name in CATEGORICAL_FEATURES)
            or values["declared_category"] not in known_categories
            or values["observed_category"] not in known_categories
            or values["context_type"] not in known_contexts
        ):
            raise TrainingDataError("Invalid categorical feature.")
        for name in INDICATOR_FEATURES + NUMERIC_FEATURES:
            value = values[name]
            try:
                valid = (
                    isinstance(value, (int, float))
                    and not isinstance(value, bool)
                    and isfinite(value)
                )
            except OverflowError:
                valid = False
            if not valid:
                raise TrainingDataError("Numeric features must be finite numbers.")
            if name in INDICATOR_FEATURES and (type(value) is not int or value not in (0, 1)):
                raise TrainingDataError("Indicators must be exactly binary integers.")
        rows.append(tuple(values[name] for name in FEATURE_NAMES))
        labels.append(sample.is_divergent)
    if set(labels) != {0, 1}:
        raise TrainingDataError("Training requires both classes.")
    return TrainingMatrix(FEATURE_NAMES, tuple(rows), tuple(labels))


def _encode_groups(samples: Sequence[GroupedTrainingSample]) -> tuple[int, ...]:
    # Replace opaque keys with ephemeral ordinals, never stored on an estimator.
    codes: dict[str, int] = {}
    return tuple(codes.setdefault(sample.group_key, len(codes)) for sample in samples)


def _both_classes(labels: tuple[BinaryLabel, ...], indices: Sequence[int]) -> bool:
    return {labels[index] for index in indices} == {0, 1}


def _split_groups(
    matrix: TrainingMatrix, groups: tuple[int, ...], config: TrainingConfig
) -> SplitPlan:
    if len(set(groups)) < config.n_splits + 1:
        raise TrainingDataError("Insufficient owners for grouped holdout and cross-validation.")
    splitter = GroupShuffleSplit(
        n_splits=config.max_split_attempts,
        test_size=config.holdout_fraction,
        random_state=config.random_state,
    )
    for raw_train, raw_test in splitter.split(matrix.rows, matrix.labels, groups):
        train = tuple(int(index) for index in raw_train)
        test = tuple(int(index) for index in raw_test)
        if not _both_classes(matrix.labels, train) or not _both_classes(matrix.labels, test):
            continue
        # Each validation fold needs both classes and disjoint owners.
        if any(
            len({groups[index] for index in train if matrix.labels[index] == label})
            < config.n_splits
            for label in (0, 1)
        ):
            continue
        train_labels = [matrix.labels[index] for index in train]
        train_groups = [groups[index] for index in train]
        cv = StratifiedGroupKFold(
            n_splits=config.n_splits, shuffle=True, random_state=config.random_state
        )
        folds = tuple(
            GroupFold(
                tuple(train[int(index)] for index in fold_train),
                tuple(train[int(index)] for index in fold_validation),
            )
            for fold_train, fold_validation in cv.split(
                [matrix.rows[index] for index in train], train_labels, train_groups
            )
        )
        if all(
            _both_classes(matrix.labels, fold.train_indices)
            and _both_classes(matrix.labels, fold.validation_indices)
            for fold in folds
        ):
            return SplitPlan(train, test, folds)
    raise TrainingDataError(
        "No valid grouped holdout and cross-validation partition found "
        "within the configured attempts."
    )


def create_grouped_split(
    samples: Sequence[GroupedTrainingSample], config: TrainingConfig = DEFAULT_TRAINING_CONFIG
) -> SplitPlan:
    matrix = build_training_matrix(samples)
    try:
        return _split_groups(matrix, _encode_groups(samples), config)
    except (ValueError, TypeError, OverflowError) as error:
        if isinstance(error, TrainingDataError):
            raise
        raise TrainingDataError("Unable to construct grouped partitions.") from None


def build_model_pipeline(
    model: ModelName,
    config: TrainingConfig = DEFAULT_TRAINING_CONFIG,
    *,
    accumulated_features: bool = False,
) -> Pipeline:
    """Return an unfitted pipeline; each fold must receive a fresh instance."""
    features = accumulated.FEATURE_NAMES if accumulated_features else FEATURE_NAMES
    categorical = accumulated.CATEGORICAL_FEATURES if accumulated_features else CATEGORICAL_FEATURES
    numeric = accumulated.NUMERIC_FEATURES if accumulated_features else NUMERIC_FEATURES
    categorical_columns = [features.index(name) for name in categorical]
    numeric_columns = [features.index(name) for name in numeric]
    indicators = (
        []
        if accumulated_features
        else [
            (
                "indicators",
                "passthrough",
                [FEATURE_NAMES.index(name) for name in INDICATOR_FEATURES],
            )
        ]
    )
    if model == "random_forest":
        estimator = RandomForestClassifier(
            n_estimators=config.rf_n_estimators,
            max_depth=config.rf_max_depth,
            min_samples_leaf=config.rf_min_samples_leaf,
            max_features=config.rf_max_features,
            class_weight=config.rf_class_weight,
            random_state=config.random_state,
            n_jobs=config.rf_n_jobs,
        )
    elif model == "logistic_regression":
        estimator = LogisticRegression(
            C=config.lr_c,
            max_iter=config.lr_max_iter,
            tol=config.lr_tol,
            solver=config.lr_solver,
            class_weight=config.lr_class_weight,
            random_state=config.random_state,
        )
    elif model == "majority_class":
        estimator = DummyClassifier(strategy="most_frequent", random_state=config.random_state)
    else:
        raise TrainingDataError("Unsupported training model.")
    preprocessor = ColumnTransformer(
        [
            (
                "categorical",
                OneHotEncoder(handle_unknown="ignore", sparse_output=False),
                categorical_columns,
            ),
            *indicators,
            (
                "numeric",
                StandardScaler() if model == "logistic_regression" else "passthrough",
                numeric_columns,
            ),
        ],
        remainder="drop",
    )
    return Pipeline([("preprocessor", preprocessor), ("classifier", estimator)])


def _metrics(
    labels: Sequence[BinaryLabel], probabilities: Sequence[float], threshold: float
) -> tuple[ModelMetrics, ConfusionMatrix]:
    if (
        len(labels) != len(probabilities)
        or not probabilities
        or any(not isfinite(value) or not 0 <= value <= 1 for value in probabilities)
    ):
        raise TrainingDataError("Invalid model probabilities.")
    predictions = [int(value >= threshold) for value in probabilities]
    precision, recall, f1, _ = precision_recall_fscore_support(
        labels, predictions, average="binary", zero_division=0
    )
    metrics = ModelMetrics(
        float(accuracy_score(labels, predictions)),
        float(precision),
        float(recall),
        float(f1),
        float(roc_auc_score(labels, probabilities)),
    )
    if any(
        not isfinite(value) or not 0 <= value <= 1
        for value in (
            metrics.accuracy,
            metrics.precision,
            metrics.recall,
            metrics.f1,
            metrics.roc_auc,
        )
    ):
        raise TrainingDataError("Invalid evaluation metrics.")
    tn, fp, fn, tp = (
        int(value) for value in confusion_matrix(labels, predictions, labels=[0, 1]).ravel()
    )
    return metrics, ConfusionMatrix(tn, fp, fn, tp)


def _summarize(folds: tuple[ModelMetrics, ...]) -> CrossValidationMetrics:
    columns = tuple(
        tuple(getattr(fold, name) for fold in folds)
        for name in ("accuracy", "precision", "recall", "f1", "roc_auc")
    )
    return CrossValidationMetrics(
        folds,
        ModelMetrics(*(fmean(values) for values in columns)),
        ModelMetrics(*(pstdev(values) for values in columns)),
    )


def _fit_evaluate(
    pipeline: Pipeline,
    matrix: TrainingMatrix,
    train: tuple[int, ...],
    validation: tuple[int, ...],
    threshold: float,
) -> tuple[ModelMetrics, ConfusionMatrix]:
    probabilities = fit_predict_probabilities(pipeline, matrix, train, validation)
    return _metrics([matrix.labels[index] for index in validation], probabilities, threshold)


def fit_predict_probabilities(
    pipeline: Pipeline,
    matrix: TrainingMatrix,
    train: tuple[int, ...],
    validation: tuple[int, ...],
) -> list[float]:
    """Fit transforms and estimator on training only; evaluate held-out rows."""
    with catch_warnings():
        # Convergence problems must be addressed, never silently ignored.
        simplefilter("error", ConvergenceWarning)
        pipeline.fit(
            [matrix.rows[index] for index in train],
            [matrix.labels[index] for index in train],
        )
    return [
        float(row[1])
        for row in pipeline.predict_proba([matrix.rows[index] for index in validation])
    ]


def _interpret(
    pipeline: Pipeline, model: ModelName, *, accumulated_features: bool = False
) -> tuple[FeatureImportance, ...]:
    preprocessor = pipeline.named_steps["preprocessor"]
    features = accumulated.FEATURE_NAMES if accumulated_features else FEATURE_NAMES
    categorical = accumulated.CATEGORICAL_FEATURES if accumulated_features else CATEGORICAL_FEATURES
    numeric = accumulated.NUMERIC_FEATURES if accumulated_features else NUMERIC_FEATURES
    indicators = () if accumulated_features else INDICATOR_FEATURES
    names = tuple(str(name) for name in preprocessor.get_feature_names_out(features))
    # Validate exact learned one-hot names and passthrough names against BE-S16.
    encoder = preprocessor.named_transformers_["categorical"]
    allowed = (
        {"categorical__" + str(name) for name in encoder.get_feature_names_out(categorical)}
        | {"indicators__" + name for name in indicators}
        | {"numeric__" + name for name in numeric}
    )
    estimator = pipeline.named_steps["classifier"]
    values = estimator.feature_importances_ if model == "random_forest" else estimator.coef_[0]
    if len(names) != len(values) or len(set(names)) != len(names) or set(names) != allowed:
        raise TrainingDataError("Transformed features violate the BE-S16 allowlist.")
    importance = tuple(
        FeatureImportance(name, float(value)) for name, value in zip(names, values, strict=True)
    )
    if any(not isfinite(item.value) for item in importance):
        raise TrainingDataError("Interpretability values must be finite.")
    if model == "random_forest":
        return tuple(sorted(importance, key=lambda item: (-item.value, item.feature_name)))
    return importance


def _evaluate_model(
    model: ModelName, matrix: TrainingMatrix, plan: SplitPlan, config: TrainingConfig
) -> tuple[Pipeline, ModelEvaluation]:
    folds = tuple(
        _fit_evaluate(
            build_model_pipeline(model, config),
            matrix,
            fold.train_indices,
            fold.validation_indices,
            config.threshold,
        )[0]
        for fold in plan.folds
    )
    pipeline = build_model_pipeline(model, config)
    holdout, confusion = _fit_evaluate(
        pipeline, matrix, plan.train_indices, plan.holdout_indices, config.threshold
    )
    interpretation = _interpret(pipeline, model)
    return pipeline, ModelEvaluation(
        model,
        _summarize(folds),
        holdout,
        confusion,
        feature_importances=interpretation if model == "random_forest" else (),
        coefficients=interpretation if model == "logistic_regression" else (),
    )


def _class_counts(labels: Sequence[BinaryLabel]) -> ClassCounts:
    return ClassCounts(labels.count(0), labels.count(1))


def train_and_evaluate(
    samples: Sequence[GroupedTrainingSample], config: TrainingConfig = DEFAULT_TRAINING_CONFIG
) -> TrainingResult:
    """Evaluate the fixed official RF and linear baseline, without model selection.

    Holdout labels control only class coverage, never tuning. A bounded deterministic
    partition search may reject datasets that need a different grouping or configuration.
    The returned estimator is fitted on training owners only, never refitted on holdout.
    """
    matrix = build_training_matrix(samples)
    groups = _encode_groups(samples)
    try:
        plan = _split_groups(matrix, groups, config)
        official_pipeline, official = _evaluate_model("random_forest", matrix, plan, config)
        _, baseline = _evaluate_model("logistic_regression", matrix, plan, config)
    except TrainingDataError:
        raise
    except ConvergenceWarning:
        raise TrainingDataError(
            "The baseline did not converge; review training configuration."
        ) from None
    except (ValueError, TypeError, OverflowError, FloatingPointError):
        raise TrainingDataError("Unable to fit or evaluate the training pipelines.") from None
    baseline_outperforms = (baseline.holdout.f1, baseline.holdout.roc_auc) > (
        official.holdout.f1,
        official.holdout.roc_auc,
    )
    return TrainingResult(
        TrainingReport(
            config=config,
            dataset_name=DATASET_NAME,
            dataset_version=DATASET_VERSION,
            category_taxonomy_version=CURRENT_CATEGORY_TAXONOMY,
            random_state=config.random_state,
            n_splits=config.n_splits,
            threshold=config.threshold,
            total_samples=len(matrix.rows),
            training_samples=len(plan.train_indices),
            holdout_samples=len(plan.holdout_indices),
            total_groups=len(set(groups)),
            training_groups=len({groups[index] for index in plan.train_indices}),
            holdout_groups=len({groups[index] for index in plan.holdout_indices}),
            class_distribution=ClassDistribution(
                _class_counts(matrix.labels),
                _class_counts([matrix.labels[index] for index in plan.train_indices]),
                _class_counts([matrix.labels[index] for index in plan.holdout_indices]),
            ),
            random_forest=official,
            baseline=baseline,
            baseline_outperforms=baseline_outperforms,
            warnings=(BASELINE_WARNING,) if baseline_outperforms else (),
        ),
        official_pipeline,
    )
