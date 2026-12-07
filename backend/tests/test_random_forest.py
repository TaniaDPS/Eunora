"""BE-S18 mechanics only; all fitted models are tiny synthetic temporary fixtures."""

import hashlib
from copy import deepcopy
from dataclasses import replace
from datetime import timedelta
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import Mock
from uuid import UUID

import joblib
import numpy as np
import pytest
import sklearn
from pydantic import ValidationError
from sklearn.ensemble import RandomForestClassifier

from app.core.config import Settings
from app.main import app
from app.ml import artifact, dataset
from app.ml.artifact import (
    ARTIFACT_VERSION,
    CLASSIFIER_TYPE,
    ModelArtifact,
    ModelArtifactError,
    load_model_artifact,
)
from app.ml.training import TrainingConfig, build_model_pipeline
from app.models import Intervention, InterventionPreference, UsageMetric
from app.services import detection
from app.services.detection import SafeDetectionStrategy, get_detection_strategy
from app.services.random_forest import RandomForestDetectionStrategy
from tests.test_detection import features
from tests.test_ml_dataset import feature_input
from tests.test_old_metrics import NOW, metric_payload
from tests.test_old_metrics import metric_client as metric_client
from tests.test_owner_isolation import owners_client as owners_client
from tests.test_owner_isolation import payload as owner_payload
from tests.test_owner_isolation import snapshot


@pytest.fixture(autouse=True)
def isolate_strategy_cache():
    get_detection_strategy.cache_clear()
    yield
    get_detection_strategy.cache_clear()


@pytest.fixture(scope="module")
def fitted_pipeline():
    rows = []
    for seconds in (30, 60, 500, 600):
        record = dataset.build_features(feature_input(observed_duration_seconds=seconds))
        assert isinstance(record, dataset.FeatureRecord)
        rows.append(tuple(record.to_dict()[name] for name in dataset.FEATURE_NAMES))
    pipeline = build_model_pipeline(
        "random_forest", TrainingConfig(rf_n_estimators=4, rf_min_samples_leaf=1)
    )
    pipeline.fit(rows, [0, 0, 1, 1])
    return pipeline


@pytest.fixture
def payload(fitted_pipeline):
    return {
        "artifact_version": ARTIFACT_VERSION,
        "model_version": "rf-test-v1",
        "dataset_version": dataset.DATASET_VERSION,
        "category_taxonomy_version": dataset.CURRENT_CATEGORY_TAXONOMY.value,
        "feature_version": dataset.FEATURE_VERSION,
        "feature_names": dataset.FEATURE_NAMES,
        "sklearn_version": sklearn.__version__,
        "positive_class": 1,
        "threshold": 0.5,
        "classifier_type": CLASSIFIER_TYPE,
        "pipeline": deepcopy(fitted_pipeline),
    }


@pytest.fixture
def artifact_dir(tmp_path):
    # Explicit cleanup, even if a test fails; pytest otherwise retains tmp_path.
    with TemporaryDirectory(dir=tmp_path) as directory:
        yield Path(directory)


def write_artifact(directory, payload):
    path = directory / "synthetic-model.joblib"
    joblib.dump(payload, path)
    return Settings(
        _env_file=None,
        detection_backend="random_forest",
        detection_model_path=str(path),
        detection_model_sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
    )


def inference_input(**changes):
    return replace(
        features(),
        window_start=feature_input().window_start,
        time_zone="America/Santiago",
        **changes,
    )


def test_rules_is_default_and_does_not_read_artifacts(monkeypatch):
    configuration = Settings(_env_file=None)
    assert configuration.detection_backend == "rules"
    monkeypatch.setattr(detection, "settings", configuration)
    loader = Mock(side_effect=AssertionError("rules must not load a model"))
    monkeypatch.setattr(artifact, "load_model_artifact", loader)
    assert get_detection_strategy().name == "rules"
    loader.assert_not_called()


@pytest.mark.parametrize(
    "changes",
    [
        {"detection_backend": "unknown"},
        {"detection_backend": "random_forest"},
        {"detection_backend": "random_forest", "detection_model_path": "local-model"},
        {"detection_backend": "random_forest", "detection_model_sha256": "a" * 64},
        {"detection_backend": "random_forest", "detection_model_path": " "},
        {
            "detection_backend": "random_forest",
            "detection_model_path": "file",
            "detection_model_sha256": "not-a-sha256",
        },
    ],
)
def test_invalid_configuration_is_rejected(changes):
    with pytest.raises(ValidationError):
        Settings(_env_file=None, **changes)


def test_valid_hash_is_checked_before_deserializing(payload, artifact_dir, monkeypatch):
    configuration = write_artifact(artifact_dir, payload)
    expected_bytes = Path(configuration.detection_model_path).read_bytes()
    real_load = joblib.load

    def verified_load(stream):
        assert stream.getvalue() == expected_bytes
        assert hashlib.sha256(stream.getvalue()).hexdigest() == configuration.detection_model_sha256
        # Replacing the path after verification cannot replace the bytes loaded.
        Path(configuration.detection_model_path).write_bytes(b"replacement fixture")
        return real_load(stream)

    loader = Mock(side_effect=verified_load)
    monkeypatch.setattr(joblib, "load", loader)
    loaded = load_model_artifact(configuration)
    loader.assert_called_once()
    assert isinstance(loaded.pipeline.named_steps["classifier"], RandomForestClassifier)
    assert loaded.model_version == "rf-test-v1"


@pytest.mark.parametrize("digest", [None, "", "wrong", "g" * 64, "a" * 63, "0" * 64])
def test_invalid_hash_never_deserializes(payload, artifact_dir, monkeypatch, digest):
    configuration = write_artifact(artifact_dir, payload).model_copy(
        update={"detection_model_sha256": digest}
    )
    loader = Mock(side_effect=AssertionError("unverified deserialization"))
    monkeypatch.setattr(joblib, "load", loader)
    with pytest.raises(ModelArtifactError, match="SHA-256|SHA256"):
        load_model_artifact(configuration)
    loader.assert_not_called()


def test_hex_hash_can_be_uppercase(payload, artifact_dir):
    configuration = write_artifact(artifact_dir, payload)
    configuration.detection_model_sha256 = configuration.detection_model_sha256.upper()
    assert load_model_artifact(configuration).model_version == "rf-test-v1"


@pytest.mark.parametrize("kind", ["missing", "directory", "corrupt", "no_path"])
def test_unreadable_or_corrupt_artifacts_are_controlled(payload, artifact_dir, kind):
    configuration = write_artifact(artifact_dir, payload)
    path = Path(configuration.detection_model_path)
    if kind == "missing":
        path.unlink()
    elif kind == "directory":
        configuration.detection_model_path = str(artifact_dir)
    elif kind == "no_path":
        configuration.detection_model_path = None
    else:
        path.write_bytes(b"corrupt fixture, no pickle")
        configuration.detection_model_sha256 = hashlib.sha256(path.read_bytes()).hexdigest()
    with pytest.raises(ModelArtifactError) as error:
        load_model_artifact(configuration)
    assert str(artifact_dir) not in str(error.value)
    assert "corrupt fixture" not in str(error.value)


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("artifact_version", "v999"),
        ("model_version", ""),
        ("model_version", "x" * 51),
        ("model_version", "secret/user/path"),
        ("dataset_version", "v999"),
        ("category_taxonomy_version", "v999"),
        ("feature_version", "v999"),
        ("feature_names", tuple(reversed(dataset.FEATURE_NAMES))),
        ("feature_names", dataset.FEATURE_NAMES[:-1]),
        ("sklearn_version", "0.0.0"),
        ("positive_class", 0),
        ("positive_class", True),
        ("threshold", -0.01),
        ("threshold", 1.01),
        ("threshold", float("nan")),
        ("threshold", float("inf")),
        ("threshold", True),
        ("classifier_type", "sklearn.linear_model.LogisticRegression"),
        ("pipeline", None),
    ],
)
def test_incompatible_metadata_is_rejected(payload, artifact_dir, field, value):
    payload[field] = value
    with pytest.raises(ModelArtifactError, match="Invalid or incompatible"):
        load_model_artifact(write_artifact(artifact_dir, payload))


@pytest.mark.parametrize(
    "field",
    [
        "artifact_version",
        "model_version",
        "dataset_version",
        "category_taxonomy_version",
        "feature_version",
        "feature_names",
        "sklearn_version",
        "positive_class",
        "threshold",
        "classifier_type",
        "pipeline",
    ],
)
def test_every_contract_field_is_required(payload, artifact_dir, field):
    del payload[field]
    with pytest.raises(ModelArtifactError):
        load_model_artifact(write_artifact(artifact_dir, payload))


@pytest.mark.parametrize(
    "kind",
    [
        "baseline",
        "unfitted",
        "missing_class",
        "wrong_class",
        "float_classes",
        "multioutput",
        "wrong_columns",
        "wrong_encoder",
        "extra_step",
        "wrong_width",
        "unfitted_tree",
        "fitted_columns",
        "fitted_encoder",
        "fitted_numeric",
        "classifier_parameters",
    ],
)
def test_incompatible_pipelines_are_rejected(payload, artifact_dir, kind):
    pipeline = payload["pipeline"]
    classifier = pipeline.named_steps["classifier"]
    if kind == "baseline":
        payload["pipeline"] = build_model_pipeline("logistic_regression")
    elif kind == "unfitted":
        payload["pipeline"] = build_model_pipeline("random_forest")
    elif kind == "missing_class":
        classifier.classes_ = np.array([0])
    elif kind == "wrong_class":
        classifier.classes_ = np.array([0, 2])
    elif kind == "float_classes":
        classifier.classes_ = np.array([0.0, 1.0])
    elif kind == "multioutput":
        classifier.classes_ = [np.array([0, 1]), np.array([0, 1])]
    elif kind == "wrong_columns":
        pipeline.named_steps["preprocessor"].transformers[0][2].reverse()
    elif kind == "wrong_encoder":
        pipeline.named_steps["preprocessor"].transformers[0][1].handle_unknown = "error"
    elif kind == "extra_step":
        pipeline.steps.insert(0, ("extra", "passthrough"))
    elif kind == "wrong_width":
        pipeline.named_steps["preprocessor"].n_features_in_ = 99
    elif kind == "unfitted_tree":
        classifier.estimators_[0] = RandomForestClassifier()
    elif kind == "fitted_columns":
        pipeline.named_steps["preprocessor"].transformers_[0][2].reverse()
    elif kind == "fitted_encoder":
        pipeline.named_steps["preprocessor"].transformers_[0][1].handle_unknown = "error"
    elif kind == "fitted_numeric":
        pipeline.named_steps["preprocessor"].transformers_[2][1].func = np.negative
    else:
        classifier.criterion = "entropy"
    with pytest.raises(ModelArtifactError):
        load_model_artifact(write_artifact(artifact_dir, payload))


@pytest.mark.parametrize(("score", "expected"), [(0.49, False), (0.5, True), (0.51, True)])
@pytest.mark.parametrize("classes", [[0, 1], [1, 0]])
def test_threshold_uses_positive_class_and_official_features(
    payload, monkeypatch, score, expected, classes
):
    model = ModelArtifact.model_validate(payload)
    pipeline = model.pipeline
    pipeline.named_steps["classifier"].classes_ = np.array(classes)
    probabilities = [score if label == 1 else 1 - score for label in classes]
    predict = Mock(return_value=np.array([probabilities]))
    monkeypatch.setattr(pipeline, "predict_proba", predict)
    builder = Mock(wraps=dataset.build_features)
    monkeypatch.setattr(dataset, "build_features", builder)
    result = RandomForestDetectionStrategy(model).evaluate(inference_input())
    assert result.should_intervene is expected
    assert result.score == score
    assert result.strategy_name == "random_forest"
    assert result.strategy_version == "rf-test-v1"
    source = builder.call_args.args[0]
    builder.assert_called_once()
    assert source.time_zone == "America/Santiago"
    assert source.window_start == inference_input().window_start
    record = builder(source)
    predict.assert_called_once_with(
        [tuple(record.to_dict()[name] for name in dataset.FEATURE_NAMES)]
    )


@pytest.mark.parametrize(
    "probabilities",
    [
        [[0.0, float("nan")]],
        [[0.0, float("inf")]],
        [[-0.1, 1.1]],
        [[1.1, -0.1]],
        [["0.5", "0.5"]],
        [[True, False]],
        [[0.5]],
        [[0.5, 0.5], [0.5, 0.5]],
        [[0.1, 0.1]],
    ],
)
def test_invalid_probabilities_fail_safely(payload, monkeypatch, probabilities):
    model = ModelArtifact.model_validate(payload)
    monkeypatch.setattr(model.pipeline, "predict_proba", lambda _: np.array(probabilities))
    result = SafeDetectionStrategy(RandomForestDetectionStrategy(model)).evaluate(inference_input())
    assert not result.should_intervene
    assert result.score == 0.0
    assert result.reason_code == "strategy_unavailable"
    assert result.strategy_name == "random_forest"


@pytest.mark.parametrize(
    "changes",
    [
        {"context_is_valid": False},
        {"opening_count": -1},
        {"planned_duration_seconds": None},
        {"observed_duration_seconds": 99999},
        {"declared_category": None},
        {"window_start": None},
        {"time_zone": None},
        {"time_zone": "Invalid/Zone"},
    ],
)
def test_insufficient_features_never_predict(payload, monkeypatch, changes):
    model = ModelArtifact.model_validate(payload)
    predict = Mock(side_effect=AssertionError("insufficient features must not be inferred"))
    monkeypatch.setattr(model.pipeline, "predict_proba", predict)
    source = replace(inference_input(), **changes)
    result = RandomForestDetectionStrategy(model).evaluate(source)
    assert not result.should_intervene
    assert result.reason_code == "insufficient_context"
    predict.assert_not_called()


async def test_rules_application_starts_without_artifact(monkeypatch):
    monkeypatch.setattr(detection, "settings", Settings(_env_file=None))
    async with app.router.lifespan_context(app):
        assert get_detection_strategy().name == "rules"


async def test_model_is_loaded_once_at_startup(payload, artifact_dir, monkeypatch):
    monkeypatch.setattr(detection, "settings", write_artifact(artifact_dir, payload))
    loader = Mock(wraps=joblib.load)
    monkeypatch.setattr(joblib, "load", loader)
    digest = Mock(wraps=hashlib.sha256)
    monkeypatch.setattr(hashlib, "sha256", digest)
    fit = Mock(side_effect=AssertionError("startup and inference must never train"))
    monkeypatch.setattr(RandomForestClassifier, "fit", fit)
    async with app.router.lifespan_context(app):
        first = get_detection_strategy()
        for _ in range(3):
            strategy = get_detection_strategy()
            assert strategy is first
            assert strategy.evaluate(inference_input()).reason_code != "strategy_unavailable"
    loader.assert_called_once()
    digest.assert_called_once()
    fit.assert_not_called()


@pytest.mark.parametrize("kind", ["missing", "hash", "corrupt", "metadata", "unfitted"])
async def test_invalid_model_prevents_startup(payload, artifact_dir, monkeypatch, kind):
    if kind == "metadata":
        del payload["feature_version"]
    elif kind == "unfitted":
        payload["pipeline"] = build_model_pipeline("random_forest")
    configuration = write_artifact(artifact_dir, payload)
    path = Path(configuration.detection_model_path)
    if kind == "missing":
        path.unlink()
    elif kind == "hash":
        configuration.detection_model_sha256 = "0" * 64
    elif kind == "corrupt":
        path.write_bytes(b"corrupt fixture")
        configuration.detection_model_sha256 = hashlib.sha256(path.read_bytes()).hexdigest()
    monkeypatch.setattr(detection, "settings", configuration)
    with pytest.raises(ModelArtifactError):
        async with app.router.lifespan_context(app):
            pytest.fail("application accepted traffic")


@pytest.mark.parametrize("outcome", ["positive", "negative", "failure"])
async def test_metric_flow_persists_model_decision(
    metric_client, payload, artifact_dir, monkeypatch, outcome, caplog
):
    h = metric_client
    h.db.get.return_value.time_zone = "America/Santiago"
    model = load_model_artifact(write_artifact(artifact_dir, payload))
    strategy = SafeDetectionStrategy(RandomForestDetectionStrategy(model))
    h.app.dependency_overrides[get_detection_strategy] = lambda: strategy
    if outcome == "failure":
        predict = Mock(side_effect=RuntimeError("sensitive input must never reach logs"))
    else:
        score = 0.8 if outcome == "positive" else 0.2
        predict = Mock(return_value=np.array([[1 - score, score]]))
    monkeypatch.setattr(model.pipeline, "predict_proba", predict)
    builder = Mock(wraps=dataset.build_features)
    monkeypatch.setattr(dataset, "build_features", builder)
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )
    assert response.status_code == 201
    body = response.json()
    metric = body["metric"]
    assert metric["strategy_name"] == "random_forest"
    assert metric["strategy_version"] == "rf-test-v1"
    assert metric["detection_score"] == (0.0 if outcome == "failure" else score)
    assert metric["divergence_detected"] is (outcome == "positive")
    assert builder.call_args.args[0].time_zone == "America/Santiago"
    assert builder.call_args.args[0].window_start == NOW - timedelta(minutes=10)
    h.db.get.assert_awaited_once_with(InterventionPreference, h.profile.id, populate_existing=True)
    stored = h.db.add.call_args_list[0].args[0]
    assert isinstance(stored, UsageMetric)
    assert stored.profile_id == h.profile.id
    assert stored.detection_score == metric["detection_score"]
    if outcome == "positive":
        intervention = h.db.add.call_args_list[1].args[0]
        assert isinstance(intervention, Intervention)
        assert intervention.score == score
        assert intervention.strategy_name == "random_forest"
        assert intervention.strategy_version == "rf-test-v1"
        assert body["intervention"]["reason_code"] == "category_divergence"
    else:
        assert body["intervention"] is None
        if outcome == "failure":
            assert metric["detection_reason"] == "strategy_unavailable"
            assert "detection_strategy_failed" in caplog.text
            assert "sensitive input" not in caplog.text
            assert "sensitive input" not in response.text


@pytest.mark.parametrize(
    "field", ["detection_model_path", "detection_model_sha256", "time_zone", "detection_backend"]
)
async def test_request_cannot_select_model_or_time_zone(metric_client, monkeypatch, field):
    h = metric_client
    loader = Mock(side_effect=AssertionError("request attempted model loading"))
    monkeypatch.setattr(joblib, "load", loader)
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, **{field: "untrusted"})
    )
    assert response.status_code == 422
    h.strategy.evaluate.assert_not_called()
    loader.assert_not_called()


def test_model_configuration_does_not_change_openapi(monkeypatch):
    app.openapi_schema = None
    before = deepcopy(app.openapi())
    monkeypatch.setattr(
        detection,
        "settings",
        Settings(
            _env_file=None,
            detection_backend="random_forest",
            detection_model_path="server-only",
            detection_model_sha256="a" * 64,
        ),
    )
    app.openapi_schema = None
    assert app.openapi() == before
    public = str(before)
    for field in ("detection_model_path", "detection_model_sha256", "detection_backend"):
        assert field not in public


@pytest.mark.parametrize("actor", [0, 1])
async def test_random_forest_preserves_owner_and_preference_isolation(
    owners_client, payload, artifact_dir, monkeypatch, actor
):
    h = owners_client
    own, other = h.owners[actor], h.owners[1 - actor]
    model = load_model_artifact(write_artifact(artifact_dir, payload))
    monkeypatch.setattr(model.pipeline, "predict_proba", Mock(return_value=np.array([[0.2, 0.8]])))
    strategy = SafeDetectionStrategy(RandomForestDetectionStrategy(model))
    # This app uses the real authentication/ownership dependencies and SQLite storage.
    test_app = h.client._transport.app
    test_app.dependency_overrides[get_detection_strategy] = lambda: strategy
    zone = "America/Santiago" if actor == 0 else "Europe/Madrid"
    h.store.get(InterventionPreference, own.profile_id).time_zone = zone
    h.store.commit()
    builder = Mock(wraps=dataset.build_features)
    monkeypatch.setattr(dataset, "build_features", builder)
    before = snapshot(h.store, other.profile_id)
    response = await h.client.post(
        "/api/v1/usage-metrics",
        headers=own.headers,
        json={**owner_payload("metric"), "intention_id": str(own.intention_id)},
    )
    assert response.status_code == 201
    assert response.json()["metric"]["strategy_name"] == "random_forest"
    assert response.json()["metric"]["detection_score"] == 0.8
    assert builder.call_args.args[0].time_zone == zone
    assert builder.call_args.args[0].declared_category == own.intention.category
    stored = h.store.get(UsageMetric, UUID(response.json()["metric"]["id"]))
    assert stored.profile_id == own.profile_id
    assert snapshot(h.store, other.profile_id) == before


@pytest.mark.parametrize("relation", ["intention_id", "focus_session_id"])
async def test_foreign_context_never_reaches_random_forest(
    owners_client, payload, artifact_dir, monkeypatch, relation
):
    h = owners_client
    own, other = h.owners
    model = load_model_artifact(write_artifact(artifact_dir, payload))
    predict = Mock(side_effect=AssertionError("foreign context must not be inferred"))
    monkeypatch.setattr(model.pipeline, "predict_proba", predict)
    h.client._transport.app.dependency_overrides[get_detection_strategy] = lambda: (
        SafeDetectionStrategy(RandomForestDetectionStrategy(model))
    )
    before = snapshot(h.store)
    response = await h.client.post(
        "/api/v1/usage-metrics",
        headers=own.headers,
        json={**owner_payload("metric"), relation: str(getattr(other, relation))},
    )
    assert response.status_code == 404
    predict.assert_not_called()
    assert snapshot(h.store) == before


@pytest.mark.parametrize("kind", ["old", "no_preference", "invalid_zone", "focus_session"])
async def test_random_forest_metric_context_boundaries(
    metric_client, payload, artifact_dir, monkeypatch, kind
):
    h = metric_client
    model = load_model_artifact(write_artifact(artifact_dir, payload))
    predict = Mock(return_value=np.array([[0.2, 0.8]]))
    monkeypatch.setattr(model.pipeline, "predict_proba", predict)
    h.app.dependency_overrides[get_detection_strategy] = lambda: SafeDetectionStrategy(
        RandomForestDetectionStrategy(model)
    )
    changes = {"intention_id": str(h.intention.id)}
    end = NOW
    if kind == "old":
        end -= timedelta(seconds=901)
    elif kind == "no_preference":
        h.db.get.return_value = None
    elif kind == "invalid_zone":
        h.db.get.return_value.time_zone = "Invalid/Zone"
    else:
        from app.domain.enums import FocusOutcome
        from app.models import FocusSession

        focus = FocusSession(
            id=h.intention.id,
            profile_id=h.profile.id,
            category="study",
            category_taxonomy_version=h.intention.category_taxonomy_version,
            started_at=h.intention.starts_at,
            planned_duration_seconds=10800,
            outcome=FocusOutcome.ACTIVE,
        )
        h.db.scalar.side_effect = [
            h.profile.id,
            h.session.id,
            h.consent,
            None,
            focus,
            None,
            None,
            0,
        ]
        changes = {"focus_session_id": str(focus.id)}
    response = await h.client.post("/api/v1/usage-metrics", json=metric_payload(end, **changes))
    assert response.status_code == 201
    body = response.json()
    assert body["metric"]["strategy_name"] == "random_forest"
    assert (body["intervention"] is not None) is (kind == "focus_session")
    if kind in ("no_preference", "invalid_zone"):
        predict.assert_not_called()
        assert body["metric"]["detection_reason"] == "insufficient_context"
    else:
        predict.assert_called_once()
        assert body["metric"]["detection_score"] == 0.8


async def test_new_lifespan_does_not_reuse_rules_instead_of_validating_required_model(monkeypatch):
    monkeypatch.setattr(detection, "settings", Settings(_env_file=None))
    async with app.router.lifespan_context(app):
        assert get_detection_strategy().name == "rules"
    monkeypatch.setattr(
        detection,
        "settings",
        Settings(
            _env_file=None,
            detection_backend="random_forest",
            detection_model_path="missing-private-artifact",
            detection_model_sha256="a" * 64,
        ),
    )
    with pytest.raises(ModelArtifactError):
        async with app.router.lifespan_context(app):
            pytest.fail("a previously cached rules strategy bypassed model validation")


async def test_new_lifespan_rechecks_artifact_bytes_at_the_same_configured_path(
    payload, artifact_dir, monkeypatch
):
    configuration = write_artifact(artifact_dir, payload)
    monkeypatch.setattr(detection, "settings", configuration)
    async with app.router.lifespan_context(app):
        assert get_detection_strategy().name == "random_forest"
    Path(configuration.detection_model_path).write_bytes(b"changed artifact bytes")
    with pytest.raises(ModelArtifactError, match="SHA-256"):
        async with app.router.lifespan_context(app):
            pytest.fail("stale model cache bypassed hash verification at a new startup")


async def test_overlapping_applications_keep_their_own_strategy(payload, artifact_dir, monkeypatch):
    from typing import Annotated

    import httpx
    from fastapi import Depends, FastAPI

    from app.main import lifespan
    from app.services.detection import DetectionStrategy

    def test_app():
        application = FastAPI(lifespan=lifespan)

        @application.get("/strategy")
        def selected_strategy(
            selected: Annotated[DetectionStrategy, Depends(get_detection_strategy)],
        ):
            return {"name": selected.name, "version": selected.version}

        return application

    first, second = test_app(), test_app()
    monkeypatch.setattr(detection, "settings", Settings(_env_file=None))
    async with first.router.lifespan_context(first):
        monkeypatch.setattr(detection, "settings", write_artifact(artifact_dir, payload))
        async with second.router.lifespan_context(second):
            async with (
                httpx.AsyncClient(
                    transport=httpx.ASGITransport(app=first), base_url="http://first"
                ) as first_client,
                httpx.AsyncClient(
                    transport=httpx.ASGITransport(app=second), base_url="http://second"
                ) as second_client,
            ):
                assert (await first_client.get("/strategy")).json()["name"] == "rules"
                assert (await second_client.get("/strategy")).json() == {
                    "name": "random_forest",
                    "version": "rf-test-v1",
                }


@pytest.mark.parametrize("name", ["random_forest", "another-backend", ""])
def test_rules_configuration_cannot_mislabel_signal_intensity_as_another_backend(name):
    with pytest.raises(ValidationError):
        Settings(_env_file=None, detection_backend="rules", detection_strategy_name=name)


@pytest.mark.parametrize(
    ("threshold", "score", "expected"),
    [
        (0.0, 0.0, True),
        (1.0, 1.0, True),
        (1.0, 0.999999, False),
    ],
)
def test_probability_threshold_extremes_are_inclusive(
    payload, monkeypatch, threshold, score, expected
):
    payload["threshold"] = threshold
    model = ModelArtifact.model_validate(payload)
    monkeypatch.setattr(
        model.pipeline, "predict_proba", Mock(return_value=np.array([[1.0 - score, score]]))
    )
    result = RandomForestDetectionStrategy(model).evaluate(inference_input())
    assert result.should_intervene is expected
    assert result.score == score
    assert bool(result.message) is expected


@pytest.mark.parametrize("version", ["", " ", "x" * 51, "/private/model.joblib", "bad\nversion"])
def test_rules_configuration_rejects_unpersistable_or_unsafe_versions(version):
    with pytest.raises(ValidationError):
        Settings(_env_file=None, detection_strategy_version=version)
