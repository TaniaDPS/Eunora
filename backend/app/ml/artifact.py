"""BE-S18 local artifact contract. A pinned hash authenticates trusted bytes only.

Joblib can execute code: the server operator must obtain both the artifact and
its expected hash from a trusted source. Compatibility checks are not a sandbox
and do not establish production approval or representative training data.
"""

import hashlib
import hmac
import io
import re
from numbers import Integral
from pathlib import Path
from typing import Final, Literal
from warnings import catch_warnings, simplefilter

import joblib  # type: ignore[import-untyped]
import sklearn  # type: ignore[import-untyped]
from pydantic import BaseModel, ConfigDict, Field, model_validator
from sklearn.compose import ColumnTransformer  # type: ignore[import-untyped]
from sklearn.ensemble import RandomForestClassifier  # type: ignore[import-untyped]
from sklearn.pipeline import Pipeline  # type: ignore[import-untyped]
from sklearn.preprocessing import FunctionTransformer, OneHotEncoder  # type: ignore[import-untyped]
from sklearn.tree import DecisionTreeClassifier  # type: ignore[import-untyped]
from sklearn.utils.validation import check_is_fitted  # type: ignore[import-untyped]

from app.core.config import Settings
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml import accumulated
from app.ml.dataset import DATASET_VERSION, FEATURE_NAMES, FEATURE_VERSION
from app.ml.training import TrainingConfig, build_model_pipeline

ARTIFACT_VERSION: Final = "eunora-rf-artifact-v1"
CLASSIFIER_TYPE: Final = "sklearn.ensemble.RandomForestClassifier"


class ModelArtifactError(ValueError):
    """Startup failure with no artifact contents, filesystem paths or user inputs."""


class ModelArtifact(BaseModel):
    """Joblib stores this exact dictionary schema, including the fitted pipeline.

    positive_class=1 follows BE-S16's is_divergent target. Model versions must
    identify a model/threshold release and fit the existing persistence columns.
    scikit-learn must match exactly; cross-version pickle loading is unsupported.
    """

    model_config = ConfigDict(
        strict=True,
        extra="forbid",
        arbitrary_types_allowed=True,
        frozen=True,
        hide_input_in_errors=True,
    )

    artifact_version: Literal["eunora-rf-artifact-v1"]
    model_version: str = Field(min_length=1, max_length=50, pattern=r"^[A-Za-z0-9][A-Za-z0-9._-]*$")
    dataset_version: str
    category_taxonomy_version: str
    feature_version: str
    feature_names: tuple[str, ...]
    sklearn_version: str
    positive_class: int
    threshold: float = Field(ge=0.0, le=1.0, allow_inf_nan=False)
    classifier_type: Literal["sklearn.ensemble.RandomForestClassifier"]
    pipeline: Pipeline = Field(repr=False)

    @model_validator(mode="after")
    def compatible_contract(self) -> "ModelArtifact":
        if (
            self.dataset_version != DATASET_VERSION
            or self.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY
            or self.feature_version != FEATURE_VERSION
            or self.feature_names != FEATURE_NAMES
            or self.sklearn_version != sklearn.__version__
            or self.positive_class != 1
        ):
            raise ValueError("Incompatible model metadata")
        return self


def positive_class_index(pipeline: Pipeline, positive_class: int) -> int:
    """Validate binary integer classes and find divergence independently of order."""
    classes = pipeline.classes_
    if (
        getattr(classes, "shape", None) != (2,)
        or any(not isinstance(value, Integral) or isinstance(value, bool) for value in classes)
        or set(classes) != {0, 1}
        or positive_class != 1
    ):
        raise ValueError("Expected binary divergence classes")
    return list(classes).index(positive_class)


def _validate_pipeline(pipeline: Pipeline, *, accumulated_features: bool = False) -> None:
    if (
        type(pipeline) is not Pipeline
        or [name for name, _ in pipeline.steps] != ["preprocessor", "classifier"]
        or pipeline.memory is not None
        or pipeline.transform_input is not None
    ):
        raise ValueError("Expected the BE-S17 pipeline")
    preprocessor = pipeline.named_steps["preprocessor"]
    classifier = pipeline.named_steps["classifier"]
    if (
        type(preprocessor) is not ColumnTransformer
        or type(classifier) is not RandomForestClassifier
    ):
        raise ValueError("Expected the BE-S17 Random Forest")
    # Reuse BE-S17's configurable parameters and builder once at load time.
    config = TrainingConfig(
        random_state=classifier.random_state,
        rf_n_estimators=classifier.n_estimators,
        rf_max_depth=classifier.max_depth,
        rf_min_samples_leaf=classifier.min_samples_leaf,
        rf_max_features=classifier.max_features,
        rf_class_weight=classifier.class_weight,
        rf_n_jobs=classifier.n_jobs,
    )
    expected = build_model_pipeline(
        "random_forest", config, accumulated_features=accumulated_features
    )
    if classifier.get_params() != expected.named_steps["classifier"].get_params():
        raise ValueError("Incompatible Random Forest parameters")
    expected_preprocessor = expected.named_steps["preprocessor"]
    for key, value in expected_preprocessor.get_params(deep=False).items():
        if key != "transformers" and preprocessor.get_params(deep=False)[key] != value:
            raise ValueError("Incompatible preprocessing configuration")
    if len(preprocessor.transformers) != len(expected_preprocessor.transformers):
        raise ValueError("Incompatible preprocessing steps")
    for actual, required in zip(
        preprocessor.transformers, expected_preprocessor.transformers, strict=True
    ):
        name, transformer, columns = actual
        required_name, required_transformer, required_columns = required
        if name != required_name or columns != required_columns:
            raise ValueError("Incompatible preprocessing columns")
        if name == "categorical":
            if (
                type(transformer) is not OneHotEncoder
                or transformer.get_params() != required_transformer.get_params()
            ):
                raise ValueError("Incompatible category encoder")
        elif transformer != required_transformer:
            raise ValueError("Incompatible numeric preprocessing")

    check_is_fitted(pipeline)
    check_is_fitted(preprocessor)
    check_is_fitted(classifier)
    check_is_fitted(preprocessor.named_transformers_["categorical"])
    # ColumnTransformer uses fitted clones during inference. Validate those too;
    # inspecting only the constructor's transformers would miss later drift.
    passthrough = FunctionTransformer(
        accept_sparse=True, check_inverse=False, feature_names_out="one-to-one"
    )
    for actual, required in zip(
        preprocessor.transformers_, expected_preprocessor.transformers, strict=True
    ):
        name, transformer, columns = actual
        required_name, required_transformer, required_columns = required
        if name != required_name or columns != required_columns:
            raise ValueError("Incompatible fitted preprocessing columns")
        reference = required_transformer if name == "categorical" else passthrough
        if (
            type(transformer) is not type(reference)
            or transformer.get_params() != reference.get_params()
        ):
            raise ValueError("Incompatible fitted preprocessing")
    if (
        pipeline.n_features_in_
        != len(accumulated.FEATURE_NAMES if accumulated_features else FEATURE_NAMES)
        or classifier.n_features_in_ != len(preprocessor.get_feature_names_out())
        or len(classifier.estimators_) != classifier.n_estimators
    ):
        raise ValueError("Incompatible fitted feature dimensions")
    for tree in classifier.estimators_:
        if type(tree) is not DecisionTreeClassifier:
            raise ValueError("Invalid fitted Random Forest tree")
        check_is_fitted(tree)


def load_model_artifact(configuration: Settings) -> ModelArtifact:
    """Read server-configured local bytes; verify all bytes before any unpickling."""
    expected_hash = configuration.detection_model_sha256
    if not expected_hash or not re.fullmatch(r"[a-fA-F0-9]{64}", expected_hash):
        raise ModelArtifactError("DETECTION_MODEL_SHA256 must contain 64 hex characters")
    if not configuration.detection_model_path:
        raise ModelArtifactError("DETECTION_MODEL_PATH is required")
    try:
        content = Path(configuration.detection_model_path).read_bytes()
    except (OSError, ValueError):
        raise ModelArtifactError("Cannot read the configured local model artifact") from None
    if not hmac.compare_digest(hashlib.sha256(content).hexdigest(), expected_hash.lower()):
        raise ModelArtifactError("Model artifact SHA-256 mismatch")
    try:
        # Deserialize the verified immutable bytes, never reopen a replaceable path.
        with catch_warnings():
            simplefilter("error")
            payload = joblib.load(io.BytesIO(content))
        artifact = ModelArtifact.model_validate(payload)
        _validate_pipeline(artifact.pipeline)
        positive_class_index(artifact.pipeline, artifact.positive_class)
    except Exception:
        raise ModelArtifactError("Invalid or incompatible Random Forest model artifact") from None
    return artifact
