"""Synthetic BE-S17 checks; these scores are not evidence of real model quality."""

from dataclasses import FrozenInstanceError, asdict, replace
from datetime import UTC, datetime
from math import isfinite

import pytest
from sklearn.compose import ColumnTransformer
from sklearn.ensemble import RandomForestClassifier
from sklearn.exceptions import ConvergenceWarning
from sklearn.linear_model import LogisticRegression
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import OneHotEncoder, StandardScaler

import app.ml.training as training
from app.domain.enums import DetectionContextType
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY, ActivityCategory
from app.ml.dataset import (
    CATEGORICAL_FEATURES,
    DATASET_NAME,
    DATASET_VERSION,
    FEATURE_NAMES,
    INDICATOR_FEATURES,
    NUMERIC_FEATURES,
    DatasetMetadata,
    FeatureInput,
    FeatureRecord,
    TrainingSample,
    build_features,
)
from app.ml.training import (
    BASELINE_WARNING,
    ConfusionMatrix,
    GroupedTrainingSample,
    ModelMetrics,
    TrainingConfig,
    TrainingDataError,
    build_model_pipeline,
    build_training_matrix,
    create_grouped_split,
    train_and_evaluate,
)


def synthetic_samples(owners=12, rows_per_owner=4):
    samples = []
    for owner in range(owners):
        for row in range(rows_per_owner):
            label = row % 2
            features = build_features(
                FeatureInput(
                    declared_category=ActivityCategory.STUDY,
                    observed_category=ActivityCategory.SOCIAL if label else ActivityCategory.STUDY,
                    context_type=(
                        DetectionContextType.INTENTION
                        if row < 2
                        else DetectionContextType.FOCUS_SESSION
                    ),
                    context_is_valid=True,
                    category_taxonomy_version=CURRENT_CATEGORY_TAXONOMY,
                    window_duration_seconds=1200,
                    observed_duration_seconds=600 if label else 60,
                    planned_duration_seconds=3600,
                    opening_count=None if row == 0 else row,
                    window_start=datetime(2026, 10, 19 + owner % 7, row, tzinfo=UTC),
                    time_zone="UTC",
                )
            )
            assert isinstance(features, FeatureRecord)
            samples.append(
                GroupedTrainingSample(
                    TrainingSample(features, label, DatasetMetadata()), f"synthetic-owner-{owner}"
                )
            )
    return tuple(samples)


@pytest.fixture(scope="module")
def samples():
    return synthetic_samples()


@pytest.fixture(scope="module")
def config():
    # Small fixtures and forests verify mechanics only.
    return TrainingConfig(n_splits=3, rf_n_estimators=12, rf_max_depth=4)


@pytest.fixture(scope="module")
def result(samples, config):
    return train_and_evaluate(samples, config)


def change_sample(samples, **changes):
    return (replace(samples[0], sample=replace(samples[0].sample, **changes)), *samples[1:])


def test_matrix_uses_only_contract_features_in_exact_order(samples, monkeypatch):
    original = FeatureRecord.to_dict
    monkeypatch.setattr(
        FeatureRecord, "to_dict", lambda self: dict(reversed(list(original(self).items())))
    )
    matrix = build_training_matrix(samples)
    assert matrix.feature_names == FEATURE_NAMES
    assert matrix.rows[0] == tuple(
        original(samples[0].sample.features)[name] for name in FEATURE_NAMES
    )
    assert matrix.labels == tuple(item.sample.is_divergent for item in samples)
    assert all(len(row) == len(FEATURE_NAMES) for row in matrix.rows)
    assert all(item.group_key not in repr(matrix.rows) for item in samples)


def test_configuration_explicitly_keeps_official_random_forest_and_linear_baseline():
    config = TrainingConfig()
    assert config.random_state == 42
    assert config.threshold == 0.5
    assert config.rf_n_estimators == 128
    assert config.rf_class_weight == "balanced_subsample"
    assert config.rf_n_jobs == 1
    assert config.lr_class_weight == "balanced"
    assert config.lr_max_iter == 2000
    for model in ("random_forest", "logistic_regression"):
        pipeline = build_model_pipeline(model, config)
        assert isinstance(pipeline, Pipeline)
        assert isinstance(pipeline.named_steps["preprocessor"], ColumnTransformer)
        assert not hasattr(pipeline.named_steps["classifier"], "classes_")
        assert pipeline.named_steps["classifier"].random_state == 42


def test_both_models_are_trained_but_only_rf_is_returned(result):
    assert isinstance(result.official_pipeline, Pipeline)
    classifier = result.official_pipeline.named_steps["classifier"]
    assert isinstance(classifier, RandomForestClassifier)
    assert list(classifier.classes_) == [0, 1]
    assert result.report.official_model == "random_forest"
    assert result.report.random_forest.model_name == "random_forest"
    assert result.report.baseline.model_name == "logistic_regression"
    assert result.report.baseline.coefficients
    assert result.report.random_forest.feature_importances
    assert result.report.baseline.feature_importances == ()
    assert result.report.random_forest.coefficients == ()


def test_report_metadata_counts_and_population(samples, config, result):
    report = result.report
    assert report.dataset_name == DATASET_NAME
    assert report.dataset_version == DATASET_VERSION
    assert report.category_taxonomy_version == CURRENT_CATEGORY_TAXONOMY
    assert report.population_scope == "labeled_intervention_candidates"
    assert report.config == config
    assert report.random_state == 42
    assert report.n_splits == 3
    assert report.threshold == 0.5
    assert report.total_samples == len(samples)
    assert report.training_samples + report.holdout_samples == report.total_samples
    assert report.training_groups + report.holdout_groups == report.total_groups == 12
    for counts, size in (
        (report.class_distribution.total, report.total_samples),
        (report.class_distribution.training, report.training_samples),
        (report.class_distribution.holdout, report.holdout_samples),
    ):
        assert counts.negative > 0 and counts.positive > 0
        assert counts.negative + counts.positive == size


def test_records_are_immutable_and_group_keys_are_hidden(samples, config, result):
    for value, attribute, replacement in (
        (samples[0], "group_key", "synthetic-other-owner"),
        (config, "threshold", 0.4),
        (result, "report", None),
        (result.report, "official_model", "logistic_regression"),
        (result.report.random_forest.holdout, "f1", 0),
    ):
        with pytest.raises(FrozenInstanceError):
            setattr(value, attribute, replacement)
    assert samples[0].group_key not in repr(samples[0])


def test_holdout_and_each_fold_have_disjoint_owners_and_both_classes(samples, config):
    plan = create_grouped_split(samples, config)
    assert plan == create_grouped_split(samples, config)
    train = set(plan.train_indices)
    test = set(plan.holdout_indices)
    assert train.isdisjoint(test)
    assert train | test == set(range(len(samples)))
    partitions = [(plan.train_indices, plan.holdout_indices)]
    validation_indices = []
    assert len(plan.folds) == config.n_splits
    for fold in plan.folds:
        assert set(fold.train_indices) | set(fold.validation_indices) == train
        assert set(fold.train_indices).isdisjoint(fold.validation_indices)
        assert test.isdisjoint(fold.train_indices + fold.validation_indices)
        validation_indices.extend(fold.validation_indices)
        partitions.append((fold.train_indices, fold.validation_indices))
    assert sorted(validation_indices) == sorted(plan.train_indices)
    for left, right in partitions:
        assert {samples[i].group_key for i in left}.isdisjoint(
            {samples[i].group_key for i in right}
        )
        assert {samples[i].sample.is_divergent for i in left} == {0, 1}
        assert {samples[i].sample.is_divergent for i in right} == {0, 1}


def test_models_use_identical_partitions_and_fit_preprocessing_only_on_training(
    samples, config, monkeypatch
):
    original = training._fit_evaluate
    calls = []

    def spy(pipeline, matrix, train, validation, threshold):
        metrics = original(pipeline, matrix, train, validation, threshold)
        preprocessor = pipeline.named_steps["preprocessor"]
        encoder = preprocessor.named_transformers_["categorical"]
        assert isinstance(encoder, OneHotEncoder)
        assert encoder.handle_unknown == "ignore"
        for position, name in enumerate(CATEGORICAL_FEATURES):
            expected = {matrix.rows[i][FEATURE_NAMES.index(name)] for i in train}
            assert set(encoder.categories_[position]) == expected
        classifier = pipeline.named_steps["classifier"]
        if isinstance(classifier, LogisticRegression):
            scaler = preprocessor.named_transformers_["numeric"]
            assert isinstance(scaler, StandardScaler)
            for position, name in enumerate(NUMERIC_FEATURES):
                expected = sum(matrix.rows[i][FEATURE_NAMES.index(name)] for i in train) / len(
                    train
                )
                assert scaler.mean_[position] == pytest.approx(expected)
        else:
            transformed = preprocessor.transform([matrix.rows[i] for i in train])
            names = list(preprocessor.get_feature_names_out(FEATURE_NAMES))
            for name in NUMERIC_FEATURES:
                position = names.index("numeric__" + name)
                assert [float(row[position]) for row in transformed] == [
                    matrix.rows[i][FEATURE_NAMES.index(name)] for i in train
                ]
        calls.append((type(classifier), train, validation))
        return metrics

    monkeypatch.setattr(training, "_fit_evaluate", spy)
    train_and_evaluate(samples, config)
    width = config.n_splits + 1
    assert len(calls) == 2 * width
    assert [(a[1], a[2]) for a in calls[:width]] == [(a[1], a[2]) for a in calls[width:]]


def test_unknown_but_valid_holdout_category_is_not_learned(samples, config):
    plan = create_grouped_split(samples, config)
    changed = tuple(
        replace(
            item,
            sample=replace(
                item.sample,
                features=replace(
                    item.sample.features, observed_category=ActivityCategory.WELLBEING
                ),
            ),
        )
        if i in plan.holdout_indices
        else item
        for i, item in enumerate(samples)
    )
    result = train_and_evaluate(changed, config)
    encoder = result.official_pipeline.named_steps["preprocessor"].named_transformers_[
        "categorical"
    ]
    assert "wellbeing" not in encoder.categories_[1]
    assert all(
        "wellbeing" not in item.feature_name
        for item in result.report.random_forest.feature_importances
    )
    matrix = build_training_matrix(changed)
    transformed = result.official_pipeline.named_steps["preprocessor"].transform(
        [matrix.rows[i] for i in plan.holdout_indices]
    )
    # One-hot block for an unseen observed category consists entirely of zeros.
    start = len(encoder.categories_[0])
    stop = start + len(encoder.categories_[1])
    assert all(float(value) == 0 for row in transformed for value in row[start:stop])


def test_indicators_remain_numeric_unscaled_in_both_pipelines(samples, config):
    matrix = build_training_matrix(samples)
    for model in ("random_forest", "logistic_regression"):
        pipeline = build_model_pipeline(model, config)
        pipeline.fit(matrix.rows, matrix.labels)
        preprocessor = pipeline.named_steps["preprocessor"]
        names = list(preprocessor.get_feature_names_out(FEATURE_NAMES))
        values = preprocessor.transform(matrix.rows)
        for name in INDICATOR_FEATURES:
            position = names.index("indicators__" + name)
            original_position = FEATURE_NAMES.index(name)
            assert [float(row[position]) for row in values] == [
                row[original_position] for row in matrix.rows
            ]


def test_deterministic_predictions_metrics_splits_and_importances(samples, config, result):
    repeated = train_and_evaluate(samples, config)
    assert repeated.report == result.report
    matrix = build_training_matrix(samples)
    assert repeated.official_pipeline.predict_proba(matrix.rows).tolist() == (
        result.official_pipeline.predict_proba(matrix.rows).tolist()
    )


def test_metrics_confusion_matrices_std_and_probabilities_are_valid(samples, result):
    for evaluation in (result.report.random_forest, result.report.baseline):
        assert len(evaluation.cross_validation.folds) == result.report.n_splits
        for metrics in (
            evaluation.holdout,
            evaluation.cross_validation.mean,
            *evaluation.cross_validation.folds,
        ):
            assert all(isfinite(value) and 0 <= value <= 1 for value in asdict(metrics).values())
        assert all(
            isfinite(value) and value >= 0
            for value in asdict(evaluation.cross_validation.std).values()
        )
        confusion = evaluation.confusion_matrix
        assert sum(asdict(confusion).values()) == result.report.holdout_samples
        assert all(value >= 0 for value in asdict(confusion).values())
    for row in result.official_pipeline.predict_proba(build_training_matrix(samples).rows):
        assert all(0 <= value <= 1 for value in row)
        assert sum(row) == pytest.approx(1)


def test_threshold_includes_probability_exactly_point_five_and_confusion_order():
    metrics, confusion = training._metrics([0, 0, 1, 1], [0.1, 0.5, 0.4, 0.9], 0.5)
    assert confusion == ConfusionMatrix(tn=1, fp=1, fn=1, tp=1)
    assert metrics == ModelMetrics(0.5, 0.5, 0.5, 0.5, 0.75)


def test_cv_mean_and_population_standard_deviation_are_correct():
    values = (ModelMetrics(0, 0, 0, 0, 0), ModelMetrics(1, 1, 1, 1, 1))
    summary = training._summarize(values)
    assert summary.mean == ModelMetrics(0.5, 0.5, 0.5, 0.5, 0.5)
    assert summary.std == ModelMetrics(0.5, 0.5, 0.5, 0.5, 0.5)


@pytest.mark.parametrize(
    "rf_f1, rf_auc, lr_f1, lr_auc, expected",
    [
        (0.5, 0.9, 0.6, 0.7, True),
        (0.5, 0.7, 0.5, 0.8, True),
        (0.6, 0.7, 0.5, 0.9, False),
        (0.5, 0.8, 0.5, 0.7, False),
        (0.5, 0.8, 0.5, 0.8, False),
    ],
)
def test_baseline_comparison_never_replaces_official_pipeline(
    samples, config, monkeypatch, rf_f1, rf_auc, lr_f1, lr_auc, expected
):
    original = training._evaluate_model

    def evaluate(model, matrix, plan, cfg):
        pipeline, evaluation = original(model, matrix, plan, cfg)
        f1, auc = (rf_f1, rf_auc) if model == "random_forest" else (lr_f1, lr_auc)
        return pipeline, replace(
            evaluation, holdout=replace(evaluation.holdout, f1=f1, roc_auc=auc)
        )

    monkeypatch.setattr(training, "_evaluate_model", evaluate)
    result = train_and_evaluate(samples, config)
    assert result.report.baseline_outperforms is expected
    assert result.report.warnings == ((BASELINE_WARNING,) if expected else ())
    assert "Review data, features and hyperparameters" in BASELINE_WARNING.message
    assert result.report.official_model == "random_forest"
    assert isinstance(result.official_pipeline.named_steps["classifier"], RandomForestClassifier)


def test_importances_and_signed_coefficients_have_only_allowed_transformed_names(result):
    preprocessor = result.official_pipeline.named_steps["preprocessor"]
    allowed_names = set(preprocessor.get_feature_names_out(FEATURE_NAMES))
    importances = result.report.random_forest.feature_importances
    assert {item.feature_name for item in importances} == allowed_names
    assert [item.value for item in importances] == sorted(
        (item.value for item in importances), reverse=True
    )
    assert sum(item.value for item in importances) == pytest.approx(1)
    coefficients = result.report.baseline.coefficients
    assert {item.feature_name for item in coefficients} == allowed_names
    assert any(item.value < 0 for item in coefficients)
    assert any(item.value > 0 for item in coefficients)
    assert all(isfinite(item.value) for item in (*importances, *coefficients))


def test_report_and_model_do_not_expose_owner_information_or_prohibited_features(samples, result):
    forbidden = (
        "profile_id",
        "session_id",
        "intention_id",
        "metric_id",
        "intervention_id",
        "group_key",
        "token",
        "hash",
        "fingerprint",
        "email",
        "private_text",
        "consent",
        "feedback",
        "false_positive",
        "detection_score",
        "divergence_detected",
        "detection_reason",
        "strategy_name",
        "strategy_version",
        "dataset_version",
        "category_taxonomy_version",
        "is_divergent",
        "timestamp",
        "time_zone",
        "response",
        "rules-v1.1",
    )
    names = (
        *FEATURE_NAMES,
        *(item.feature_name for item in result.report.random_forest.feature_importances),
        *(item.feature_name for item in result.report.baseline.coefficients),
    )
    assert not any(word in name for name in names for word in forbidden)
    serialized = repr(asdict(result.report))
    assert "group_key" not in serialized
    assert "rows" not in asdict(result.report)
    for item in samples:
        assert item.group_key not in serialized
        assert item.group_key not in repr(result.official_pipeline.get_params())


def test_imbalanced_dataset_trains_with_both_classes_and_balanced_weights(config):
    samples = synthetic_samples(rows_per_owner=10)
    samples = tuple(
        replace(item, sample=replace(item.sample, is_divergent=int(index % 10 == 1)))
        for index, item in enumerate(samples)
    )
    result = train_and_evaluate(samples, config)
    assert result.report.class_distribution.total.negative == 108
    assert result.report.class_distribution.total.positive == 12
    assert result.official_pipeline.named_steps["classifier"].class_weight == "balanced_subsample"


def test_empty_dataset_is_a_controlled_error():
    with pytest.raises(TrainingDataError, match="nonempty"):
        train_and_evaluate(())


def test_single_class_is_a_controlled_error(samples, config):
    changed = tuple(replace(item, sample=replace(item.sample, is_divergent=0)) for item in samples)
    with pytest.raises(TrainingDataError, match="both classes"):
        train_and_evaluate(changed, config)


def test_insufficient_owners_is_a_controlled_error(config):
    with pytest.raises(TrainingDataError, match="Insufficient owners"):
        train_and_evaluate(synthetic_samples(owners=3), config)


def test_impossible_holdout_does_not_split_a_single_positive_owner(samples, config):
    changed = tuple(
        replace(
            item,
            sample=replace(item.sample, is_divergent=int(item.group_key == "synthetic-owner-0")),
        )
        for item in samples
    )
    with pytest.raises(TrainingDataError, match="No valid grouped"):
        train_and_evaluate(changed, config)


def test_impossible_grouped_cv_does_not_fall_back_to_row_splits(samples, config):
    changed = tuple(
        replace(
            item,
            sample=replace(
                item.sample,
                is_divergent=int(item.group_key in ("synthetic-owner-0", "synthetic-owner-1")),
            ),
        )
        for item in samples
    )
    with pytest.raises(TrainingDataError, match="No valid grouped"):
        train_and_evaluate(changed, config)


@pytest.mark.parametrize(
    "metadata",
    [
        DatasetMetadata(dataset_version="synthetic-incompatible-version"),
        DatasetMetadata(category_taxonomy_version="synthetic-incompatible-taxonomy"),
    ],
)
def test_incompatible_dataset_or_taxonomy(samples, config, metadata):
    with pytest.raises(TrainingDataError, match="Incompatible"):
        train_and_evaluate(change_sample(samples, metadata=metadata), config)


@pytest.mark.parametrize("label", [-1, 2, True, False, 0.0, 1.0, "1", None])
def test_labels_are_exact_binary_integers(samples, config, label):
    with pytest.raises(TrainingDataError, match="binary integers"):
        train_and_evaluate(change_sample(samples, is_divergent=label), config)


@pytest.mark.parametrize("number", [float("nan"), float("inf"), -float("inf"), 10**400, "1", True])
def test_nonfinite_or_nonnumeric_values_are_rejected(samples, config, number):
    features = replace(samples[0].sample.features, observed_window_ratio=number)
    with pytest.raises(TrainingDataError, match="finite"):
        train_and_evaluate(change_sample(samples, features=features), config)


@pytest.mark.parametrize("indicator", [2, -1, True, 0.0])
def test_invalid_indicator_is_rejected(samples, config, indicator):
    features = replace(samples[0].sample.features, categories_match=indicator)
    with pytest.raises(TrainingDataError):
        train_and_evaluate(change_sample(samples, features=features), config)


@pytest.mark.parametrize("alteration", ["missing", "extra"])
def test_required_feature_allowlist_rejects_missing_and_extra_columns(
    samples, config, monkeypatch, alteration
):
    original = FeatureRecord.to_dict

    def invalid(self):
        values = original(self)
        if alteration == "missing":
            values.pop(FEATURE_NAMES[0])
        else:
            values["synthetic_private_field"] = "synthetic-private-content"
        return values

    monkeypatch.setattr(FeatureRecord, "to_dict", invalid)
    with pytest.raises(TrainingDataError, match="allowlist") as error:
        train_and_evaluate(samples, config)
    assert "synthetic_private_field" not in str(error.value)
    assert "synthetic-private-content" not in str(error.value)


def test_invalid_category_does_not_enter_one_hot_names(samples, config, monkeypatch):
    original = FeatureRecord.to_dict

    def invalid(self):
        return original(self) | {"observed_category": "synthetic-private-content"}

    monkeypatch.setattr(FeatureRecord, "to_dict", invalid)
    with pytest.raises(TrainingDataError, match="categorical") as error:
        train_and_evaluate(samples, config)
    assert "synthetic-private-content" not in str(error.value)


@pytest.mark.parametrize("group_key", ["", " ", None, 3])
def test_invalid_group_key_is_not_exposed(samples, config, group_key):
    changed = (replace(samples[0], group_key=group_key), *samples[1:])
    with pytest.raises(TrainingDataError, match="grouped training sample"):
        train_and_evaluate(changed, config)


def test_training_accepts_only_grouped_be_s16_samples(samples, config):
    for invalid in ((samples[0].sample,), (replace(samples[0], sample=object()),)):
        with pytest.raises(TrainingDataError, match="grouped training sample"):
            train_and_evaluate(invalid, config)


@pytest.mark.parametrize(
    "changes",
    [
        {"random_state": -1},
        {"random_state": True},
        {"random_state": 2**32},
        {"holdout_fraction": 0},
        {"holdout_fraction": 1},
        {"holdout_fraction": float("nan")},
        {"n_splits": 1},
        {"n_splits": True},
        {"threshold": 0.4},
        {"threshold": float("inf")},
        {"max_split_attempts": 0},
        {"rf_n_estimators": 0},
        {"rf_max_depth": 0},
        {"rf_min_samples_leaf": 0},
        {"rf_n_jobs": 0},
        {"rf_n_jobs": -2},
        {"rf_class_weight": "balanced"},
        {"lr_c": 0},
        {"lr_max_iter": 0},
        {"lr_tol": 0},
        {"lr_solver": "synthetic-invalid"},
        {"lr_class_weight": None},
    ],
)
def test_invalid_configuration_is_controlled(changes):
    with pytest.raises(TrainingDataError, match="configuration"):
        TrainingConfig(**changes)


def test_sklearn_failure_is_controlled_and_redacted(samples, config, monkeypatch):
    def fail(*args, **kwargs):
        raise ValueError("synthetic-private-content synthetic-owner-0")

    monkeypatch.setattr(training, "_evaluate_model", fail)
    with pytest.raises(TrainingDataError, match="Unable to fit") as error:
        train_and_evaluate(samples, config)
    assert "synthetic-private-content" not in str(error.value)
    assert "synthetic-owner-0" not in str(error.value)
    assert error.value.__suppress_context__


def test_baseline_convergence_warning_is_not_ignored(samples, config, monkeypatch):
    def fail(*args, **kwargs):
        raise ConvergenceWarning("synthetic-private-content")

    monkeypatch.setattr(training, "_evaluate_model", fail)
    with pytest.raises(TrainingDataError, match="did not converge"):
        train_and_evaluate(samples, config)


@pytest.mark.parametrize("probabilities", [[0.1, float("nan")], [-0.1, 0.8], [0.2, 1.1], [0.2]])
def test_invalid_probabilities_are_controlled(probabilities):
    with pytest.raises(TrainingDataError, match="probabilities"):
        training._metrics([0, 1], probabilities, 0.5)


def test_no_baseline_pipeline_is_exposed_as_selected_model(result):
    assert set(asdict(result.report)) >= {"random_forest", "baseline", "official_model"}
    assert not hasattr(result, "baseline_pipeline")
    assert not hasattr(result, "selected_baseline")


def test_holdout_values_never_influence_fitted_estimators(samples, config, result):
    plan = create_grouped_split(samples, config)
    changed = tuple(
        replace(
            item,
            sample=replace(
                item.sample,
                features=replace(
                    item.sample.features,
                    opening_count=100000,
                    observed_planned_ratio=1000.0,
                ),
            ),
        )
        if index in plan.holdout_indices
        else item
        for index, item in enumerate(samples)
    )
    repeated = train_and_evaluate(changed, config)
    assert repeated.report.random_forest.feature_importances == (
        result.report.random_forest.feature_importances
    )
    assert repeated.report.baseline.coefficients == result.report.baseline.coefficients
    assert repeated.report.random_forest.cross_validation == (
        result.report.random_forest.cross_validation
    )
    assert repeated.report.baseline.cross_validation == result.report.baseline.cross_validation


def test_owner_key_renaming_has_no_effect_on_features_or_training(samples, config, result):
    changed = tuple(
        replace(item, group_key="synthetic-renamed-" + item.group_key) for item in samples
    )
    assert build_training_matrix(changed) == build_training_matrix(samples)
    repeated = train_and_evaluate(changed, config)
    assert repeated.report == result.report


def test_nonconvergence_emitted_during_sklearn_fit_is_controlled(samples, config, monkeypatch):
    from warnings import warn

    def fail(*args, **kwargs):
        warn("synthetic-private-content", ConvergenceWarning, stacklevel=2)

    monkeypatch.setattr(LogisticRegression, "fit", fail)
    with pytest.raises(TrainingDataError, match="did not converge") as error:
        train_and_evaluate(samples, config)
    assert "synthetic-private-content" not in str(error.value)


def test_partition_library_errors_are_redacted(samples, config, monkeypatch):
    def fail(*args, **kwargs):
        raise ValueError("synthetic-private-content synthetic-owner-0")

    monkeypatch.setattr(training, "_split_groups", fail)
    with pytest.raises(TrainingDataError, match="Unable to construct") as error:
        create_grouped_split(samples, config)
    assert "synthetic-owner-0" not in str(error.value)


def test_unsupported_model_cannot_become_official():
    with pytest.raises(TrainingDataError, match="Unsupported"):
        build_model_pipeline("synthetic-other-model")


@pytest.mark.parametrize("value", [None, [], {}, 3, "unknown"])
def test_malformed_categorical_values_are_controlled(samples, config, monkeypatch, value):
    original = FeatureRecord.to_dict

    def invalid(self):
        return original(self) | {"observed_category": value}

    monkeypatch.setattr(FeatureRecord, "to_dict", invalid)
    with pytest.raises(TrainingDataError, match="categorical"):
        train_and_evaluate(samples, config)


def test_malformed_feature_record_is_controlled(samples, config):
    with pytest.raises(TrainingDataError, match="BE-S16"):
        train_and_evaluate(change_sample(samples, features=object()), config)


def test_invalid_feature_conversion_is_redacted(samples, config, monkeypatch):
    def fail(*args, **kwargs):
        raise ValueError("synthetic-private-content")

    monkeypatch.setattr(FeatureRecord, "to_dict", fail)
    with pytest.raises(TrainingDataError, match="BE-S16 feature record") as error:
        train_and_evaluate(samples, config)
    assert "synthetic-private-content" not in str(error.value)


def test_transformed_name_outside_allowlist_is_rejected(result, monkeypatch):
    preprocessor = result.official_pipeline.named_steps["preprocessor"]
    original_names = preprocessor.get_feature_names_out(FEATURE_NAMES)
    invalid_names = ["synthetic_private_column", *list(original_names)[1:]]
    monkeypatch.setattr(preprocessor, "get_feature_names_out", lambda *args: invalid_names)
    with pytest.raises(TrainingDataError, match="allowlist") as error:
        training._interpret(result.official_pipeline, "random_forest")
    assert "synthetic_private_column" not in str(error.value)


def test_nonfinite_importance_is_rejected(result, monkeypatch):
    estimator_type = type(result.official_pipeline.named_steps["classifier"])
    width = len(result.report.random_forest.feature_importances)
    monkeypatch.setattr(
        estimator_type, "feature_importances_", property(lambda self: [float("nan")] * width)
    )
    with pytest.raises(TrainingDataError, match="finite"):
        training._interpret(result.official_pipeline, "random_forest")
