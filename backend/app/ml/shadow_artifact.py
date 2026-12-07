"""Load only locally pinned releases approved for acceptance shadow inference."""

import io
import logging
from dataclasses import dataclass, field
from datetime import UTC, datetime, timedelta
from functools import lru_cache
from pathlib import Path
from threading import Lock
from typing import Literal

import joblib  # type: ignore[import-untyped]
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field

from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml import acceptance, accumulated
from app.ml.artifact import positive_class_index
from app.ml.candidate import CandidateDataError
from app.ml.dataset import FeatureValue
from app.ml.offline import AccumulatedArtifact, read_json, verified_bytes
from app.services.consents import acceptance_notice_versions

logger = logging.getLogger(__name__)
_load_lock = Lock()


class ShadowRelease(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, hide_input_in_errors=True)

    version: Literal["eunora-acceptance-shadow-release-v1"]
    candidate_manifest_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    consent_notice_versions: dict[str, str]
    reviewed_at: AwareDatetime
    expires_at: AwareDatetime
    shadow_authorized: Literal[True]


class CandidateManifest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, hide_input_in_errors=True)

    artifact_version: Literal["eunora-acceptance-rf-artifact-v2"]
    data_origin: Literal["verified_real"]
    operational_activation_allowed: Literal[False]
    production_approved: Literal[False]
    generated_at: AwareDatetime
    dataset_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    source_manifest_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    source_registry_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    report_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    artifact_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    provenance_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    privacy_review_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")


@dataclass(frozen=True, slots=True)
class ShadowModel:
    version: str
    release: ShadowRelease
    artifact: AccumulatedArtifact = field(repr=False)
    positive_index: int

    def probability(self, features: dict[str, FeatureValue]) -> float:
        values = accumulated.feature_values(features)
        return float(self.artifact.pipeline.predict_proba([values])[0][self.positive_index])


def load_shadow_model(directory: Path, release_sha256: str) -> ShadowModel:
    release_bytes = verified_bytes(directory / "release.json", release_sha256)
    release_document = read_json(release_bytes)
    if (
        not isinstance(release_document, dict)
        or release_document.get("shadow_authorized") is not True
    ):
        raise CandidateDataError("Explicit shadow authorization is required.")
    release = ShadowRelease.model_validate_json(release_bytes)
    manifest_bytes = verified_bytes(directory / "manifest.json", release.candidate_manifest_sha256)
    manifest_document = read_json(manifest_bytes)
    if (
        not isinstance(manifest_document, dict)
        or manifest_document.get("data_origin") != "verified_real"
        or manifest_document.get("artifact_version") != accumulated.ARTIFACT_VERSION
        or manifest_document.get("production_approved") is not False
        or manifest_document.get("operational_activation_allowed") is not False
    ):
        raise CandidateDataError("Incompatible shadow candidate provenance.")
    manifest = CandidateManifest.model_validate_json(manifest_bytes)
    if (
        release.consent_notice_versions != acceptance_notice_versions(accumulated_features=True)
        or not manifest.generated_at
        <= release.reviewed_at
        <= datetime.now(UTC)
        < release.expires_at
        or release.expires_at > manifest.generated_at + timedelta(days=30)
    ):
        raise CandidateDataError("Shadow authorization is expired or incompatible.")
    report = read_json(verified_bytes(directory / "report.json", manifest.report_sha256))
    contracts = {
        "dataset_version": accumulated.DATASET_VERSION,
        "target_name": acceptance.TARGET_NAME,
        "target_version": acceptance.TARGET_VERSION,
        "evidence_version": accumulated.EVIDENCE_VERSION,
        "feature_version": accumulated.FEATURE_VERSION,
        "category_taxonomy_version": CURRENT_CATEGORY_TAXONOMY.value,
        "data_origin": "verified_real",
    }
    if (
        not isinstance(report, dict)
        or report.get("contracts") != contracts
        or report.get("official_candidate") != "random_forest"
        or report.get("manifest_sha256") != manifest.source_manifest_sha256
        or report.get("source_registry_sha256") != manifest.source_registry_sha256
        or report.get("dataset_sha256") != manifest.dataset_sha256
        or report.get("privacy_review_sha256") != manifest.privacy_review_sha256
    ):
        raise CandidateDataError("Shadow artifact provenance does not match training.")
    candidate = verified_bytes(directory / "candidate.joblib", manifest.artifact_sha256)
    artifact = AccumulatedArtifact.model_validate(joblib.load(io.BytesIO(candidate)))
    if (
        artifact.data_origin != "verified_real"
        or artifact.dataset_sha256 != manifest.dataset_sha256
        or artifact.report_sha256 != manifest.report_sha256
    ):
        raise CandidateDataError("Shadow artifact does not match its manifest.")
    return ShadowModel(
        manifest.artifact_sha256,
        release,
        artifact,
        positive_class_index(artifact.pipeline, 1),
    )


@lru_cache(maxsize=1)
def _load_once(directory: Path, release_sha256: str) -> ShadowModel | None:
    try:
        return load_shadow_model(directory, release_sha256)
    except Exception:
        logger.warning("Acceptance shadow model unavailable")
        return None


def cached_shadow_model(directory: Path, release_sha256: str) -> ShadowModel | None:
    with _load_lock:
        return _load_once(directory, release_sha256)
