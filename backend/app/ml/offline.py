"""Trusted JSON bundle validation and offline candidate production. No DB access."""

import hashlib
import hmac
import json
import os
import platform
import re
import shutil
import tempfile
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, Literal

import joblib  # type: ignore[import-untyped]
import sklearn  # type: ignore[import-untyped]
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, ValidationError, model_validator
from sklearn.pipeline import Pipeline  # type: ignore[import-untyped]

from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml import acceptance, accumulated
from app.ml.acceptance import AcceptanceRow, AcceptanceSample, AccumulatedAcceptanceRow, DataOrigin
from app.ml.acceptance_training import train_acceptance
from app.ml.artifact import CLASSIFIER_TYPE, _validate_pipeline, positive_class_index
from app.ml.candidate import CandidateDataError
from app.ml.dataset import FEATURE_NAMES, FEATURE_VERSION, ExcludedSample, validate_feature_snapshot
from app.ml.export import QualitySummary, _restrict_permissions
from app.ml.paths import external_output
from app.ml.training import DEFAULT_TRAINING_CONFIG, TrainingConfig, TrainingDataError
from app.services.consents import acceptance_notice_versions

HASH_PATTERN = r"[a-f0-9]{64}"
ROW_FIELDS = {
    "group_key",
    "evidence_key",
    *FEATURE_NAMES,
    acceptance.TARGET_NAME,
    "dataset_version",
    "target_version",
    "evidence_version",
    "feature_version",
    "category_taxonomy_version",
}


def _unique_object(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise CandidateDataError("Duplicate JSON key.")
        result[key] = value
    return result


def read_json(content: bytes) -> Any:
    try:
        return json.loads(content, object_pairs_hook=_unique_object)
    except (ValueError, UnicodeError):
        raise CandidateDataError("Invalid JSON document.") from None


def verified_bytes(path: Path, expected_sha256: str) -> bytes:
    if re.fullmatch(HASH_PATTERN, expected_sha256) is None or path.is_symlink():
        raise CandidateDataError("A trusted SHA-256 and regular file are required.")
    content = path.read_bytes()
    if not hmac.compare_digest(hashlib.sha256(content).hexdigest(), expected_sha256):
        raise CandidateDataError("Input integrity verification failed.")
    return content


def notice_versions() -> dict[str, str]:
    return acceptance_notice_versions()


class PrivacyReview(BaseModel):
    """Trusted operator attestation after checking consent/deletion restrictions.

    The offline process cannot discover new revocations. The issuer must check
    both consent types and deletions immediately before authorizing this run.
    Hashes authenticate trusted bytes, not the truth of operator attestations.
    """

    model_config = ConfigDict(extra="forbid", strict=True, hide_input_in_errors=True)
    version: Literal["eunora-offline-privacy-review-v2"]
    manifest_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    dataset_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    source_registry_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    consent_notice_versions: dict[str, str]
    reviewed_at: AwareDatetime
    expires_at: AwareDatetime
    authorized: Literal[True]
    restricted_subjects: tuple[str, ...] = Field(repr=False)


def load_acceptance_bundle(
    bundle: Path,
    *,
    manifest_sha256: str,
    privacy_review: Path,
    privacy_review_sha256: str,
    data_origin: DataOrigin,
) -> tuple[list[AcceptanceSample], dict[str, Any], bytes, PrivacyReview]:
    """Validate immutable bytes before fitting, including diagnostic-only exports."""
    manifest = read_json(verified_bytes(bundle / "manifest.json", manifest_sha256))
    if not isinstance(manifest, dict):
        raise CandidateDataError("Invalid acceptance manifest.")
    expected_fields = set(QualitySummary().manifest("", datetime.now(UTC))) | {
        "target_name",
        "target_version",
        "evidence_version",
        "data_origin",
        "source_registry_sha256",
        "provenance_sha256",
        "consent_notice_versions",
        "operational_activation_allowed",
    }
    if set(manifest) != expected_fields:
        raise CandidateDataError("Unexpected acceptance manifest fields.")
    counters = (
        "examined_records",
        "included_samples",
        "pseudonymous_groups",
        "positive_labels",
        "negative_labels",
        "minimum_groups_per_class",
    )
    exclusions = manifest.get("exclusions")
    if (
        any(type(manifest[key]) is not int or manifest[key] < 0 for key in counters)
        or not isinstance(exclusions, dict)
        or any(type(value) is not int or value < 0 for value in exclusions.values())
        or manifest["examined_records"] != manifest["included_samples"] + sum(exclusions.values())
    ):
        raise CandidateDataError("Invalid acceptance manifest counters.")
    is_accumulated = manifest["dataset_version"] == accumulated.DATASET_VERSION
    notices = acceptance_notice_versions(accumulated_features=is_accumulated)
    contracts = {
        "dataset_version": accumulated.DATASET_VERSION
        if is_accumulated
        else acceptance.DATASET_VERSION,
        "target_name": acceptance.TARGET_NAME,
        "target_version": acceptance.TARGET_VERSION,
        "evidence_version": accumulated.EVIDENCE_VERSION
        if is_accumulated
        else acceptance.EVIDENCE_VERSION,
        "feature_version": accumulated.FEATURE_VERSION if is_accumulated else FEATURE_VERSION,
        "category_taxonomy_version": CURRENT_CATEGORY_TAXONOMY.value,
        "data_origin": data_origin,
        "consent_notice_versions": notices,
        "population_scope": accumulated.POPULATION
        if is_accumulated
        else "rule_eligible_individual_interventions_with_explicit_response",
    }
    if (
        data_origin not in ("verified_real", "synthetic")
        or any(manifest.get(name) != value for name, value in contracts.items())
        or any(
            manifest.get(key) is not False
            for key in (
                "production_approved",
                "representative_data_confirmed",
                "operational_activation_allowed",
            )
        )
    ):
        raise CandidateDataError("Incompatible or unauthorized acceptance manifest.")
    try:
        content = verified_bytes(bundle / "dataset.jsonl", manifest["dataset_sha256"])
        provenance_bytes = verified_bytes(
            bundle / "provenance.private.json", manifest["provenance_sha256"]
        )
        review_bytes = verified_bytes(privacy_review, privacy_review_sha256)
        review_document = read_json(review_bytes)
        if not isinstance(review_document, dict) or review_document.get("authorized") is not True:
            raise CandidateDataError("Explicit privacy authorization is required.")
        review = PrivacyReview.model_validate_json(review_bytes)
        generated_at = datetime.fromisoformat(manifest["generated_at"])
    except (KeyError, TypeError, ValueError, ValidationError):
        raise CandidateDataError(
            "Missing or invalid bundle authorization and integrity metadata."
        ) from None
    # The exact manifest binds the private sidecar hash as well as rows and
    # metadata. A new trusted manifest still requires a new privacy review.
    if not hmac.compare_digest(review.manifest_sha256, manifest_sha256):
        raise CandidateDataError("Privacy review does not authorize this manifest.")
    provenance = read_json(provenance_bytes)
    if (
        not isinstance(provenance, dict)
        or set(provenance) != {"version", "subjects"}
        or provenance["version"] != 1
        or not isinstance(provenance["subjects"], dict)
    ):
        raise CandidateDataError("Invalid restricted provenance.")
    subjects = provenance["subjects"]
    if (
        generated_at.tzinfo is None
        or not generated_at <= review.reviewed_at <= datetime.now(UTC) < review.expires_at
        or review.dataset_sha256 != manifest["dataset_sha256"]
        or review.source_registry_sha256 != manifest.get("source_registry_sha256")
        or re.fullmatch(HASH_PATTERN, review.source_registry_sha256) is None
        or review.consent_notice_versions != notices
        or any(re.fullmatch(HASH_PATTERN, value) is None for value in review.restricted_subjects)
        or set(review.restricted_subjects).intersection(subjects)
        or any(
            not isinstance(key, str)
            or not isinstance(value, str)
            or re.fullmatch(HASH_PATTERN, key) is None
            or re.fullmatch(HASH_PATTERN, value) is None
            for key, value in subjects.items()
        )
    ):
        raise CandidateDataError("Dataset privacy review does not authorize this run.")
    rows: list[AcceptanceSample] = []
    summary = QualitySummary()
    feature_names = accumulated.FEATURE_NAMES if is_accumulated else FEATURE_NAMES
    row_fields = (ROW_FIELDS - set(FEATURE_NAMES)) | set(feature_names)
    evidence_keys: set[str] = set()
    for line in content.splitlines():
        row = read_json(line)
        if not isinstance(row, dict) or set(row) != row_fields:
            raise CandidateDataError("Unexpected acceptance row fields.")
        if any(
            row.get(key) != contracts[key]
            for key in (
                "dataset_version",
                "target_version",
                "evidence_version",
                "feature_version",
                "category_taxonomy_version",
            )
        ):
            raise CandidateDataError("Incompatible acceptance row versions.")
        if any(not isinstance(row[key], str) for key in ("group_key", "evidence_key")):
            raise CandidateDataError("Invalid acceptance pseudonyms.")
        feature_dict = {key: row[key] for key in feature_names}
        candidate: AcceptanceSample
        if is_accumulated:
            candidate = AccumulatedAcceptanceRow(
                row["group_key"], row["evidence_key"], feature_dict, row[acceptance.TARGET_NAME]
            )
        else:
            features = validate_feature_snapshot(feature_dict)
            if isinstance(features, ExcludedSample):
                raise CandidateDataError("Invalid acceptance features.")
            candidate = AcceptanceRow(
                row["group_key"], row["evidence_key"], features, row[acceptance.TARGET_NAME]
            )
        candidate.to_dict()
        if candidate.evidence_key in evidence_keys:
            raise CandidateDataError("Duplicate acceptance evidence.")
        evidence_keys.add(candidate.evidence_key)
        rows.append(candidate)
        label = candidate.intervention_accepted
        summary.included += 1
        summary.labels[label] += 1
        summary.groups.add(candidate.group_key)
        summary.class_groups[label].add(candidate.group_key)
        summary.count_categories(feature_dict, accumulated_features=is_accumulated)
    if set(subjects.values()) != summary.groups or len(subjects) != len(summary.groups):
        raise CandidateDataError("Restricted provenance does not match dataset owners.")
    recomputed = summary.manifest(manifest["dataset_sha256"], generated_at)
    for key in (
        "included_samples",
        "pseudonymous_groups",
        "positive_labels",
        "negative_labels",
        "declared_category_distribution",
        "observed_category_distribution",
        "context_type_distribution",
        "minimum_technical_checks",
        "minimum_technical_checks_passed",
        "minimum_groups_per_class",
        "direct_identifiers_absent",
        "owner_grouping_applied",
    ):
        if manifest.get(key) != recomputed[key]:
            raise CandidateDataError("Manifest aggregates disagree with the dataset.")
    if recomputed["minimum_technical_checks_passed"] is not True:
        raise TrainingDataError("Dataset fails technical sufficiency checks; no artifact produced.")
    return rows, manifest, provenance_bytes, review


class AcceptanceArtifact(BaseModel):
    """Distinct schema intentionally rejected by the historical runtime loader."""

    model_config = ConfigDict(
        strict=True, extra="forbid", arbitrary_types_allowed=True, hide_input_in_errors=True
    )
    artifact_version: Literal["eunora-acceptance-rf-artifact-v1"]
    target_name: Literal["intervention_accepted"]
    target_version: Literal["eunora-acceptance-target-v1"]
    dataset_version: Literal["eunora-acceptance-dataset-v1"]
    evidence_version: Literal["individual-metric-v1"]
    feature_version: Literal["eunora-divergence-features-v1"]
    data_origin: DataOrigin
    operational_activation_allowed: Literal[False]
    dataset_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    report_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    feature_names: tuple[str, ...]
    category_taxonomy_version: str
    sklearn_version: str
    classifier_type: Literal["sklearn.ensemble.RandomForestClassifier"]
    positive_class: Literal[1]
    threshold: float = Field(ge=0.0, le=1.0, allow_inf_nan=False)
    pipeline: Pipeline = Field(repr=False)

    @model_validator(mode="after")
    def compatible_candidate(self) -> "AcceptanceArtifact":
        if (
            self.feature_names != FEATURE_NAMES
            or self.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY.value
            or self.sklearn_version != sklearn.__version__
            or self.threshold != DEFAULT_TRAINING_CONFIG.threshold
            or self.operational_activation_allowed is not False
        ):
            raise ValueError("Incompatible offline acceptance artifact.")
        _validate_pipeline(self.pipeline)
        positive_class_index(self.pipeline, 1)
        return self


class AccumulatedArtifact(BaseModel):
    """Offline candidate. A separately pinned release is required for scoring."""

    model_config = ConfigDict(
        strict=True, extra="forbid", arbitrary_types_allowed=True, hide_input_in_errors=True
    )
    artifact_version: Literal["eunora-acceptance-rf-artifact-v2"]
    target_name: Literal["intervention_accepted"]
    target_version: Literal["eunora-acceptance-target-v1"]
    dataset_version: Literal["eunora-acceptance-dataset-v2"]
    evidence_version: Literal["accumulated-rules-v1"]
    feature_version: Literal["eunora-acceptance-accumulated-features-v1"]
    data_origin: DataOrigin
    operational_activation_allowed: Literal[False]
    dataset_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    report_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    feature_names: tuple[str, ...]
    category_taxonomy_version: str
    sklearn_version: str
    classifier_type: Literal["sklearn.ensemble.RandomForestClassifier"]
    positive_class: Literal[1]
    threshold: float = Field(ge=0.0, le=1.0, allow_inf_nan=False)
    pipeline: Pipeline = Field(repr=False)

    @model_validator(mode="after")
    def compatible_candidate(self) -> "AccumulatedArtifact":
        if (
            self.feature_names != accumulated.FEATURE_NAMES
            or self.category_taxonomy_version != CURRENT_CATEGORY_TAXONOMY.value
            or self.sklearn_version != sklearn.__version__
            or self.threshold != DEFAULT_TRAINING_CONFIG.threshold
            or self.operational_activation_allowed is not False
        ):
            raise ValueError("Incompatible accumulated acceptance artifact.")
        _validate_pipeline(self.pipeline, accumulated_features=True)
        positive_class_index(self.pipeline, 1)
        return self


def _json_bytes(value: object) -> bytes:
    return (json.dumps(value, sort_keys=True, indent=2, allow_nan=False) + "\n").encode()


def train_bundle(
    bundle: Path,
    output: Path,
    *,
    manifest_sha256: str,
    privacy_review: Path,
    privacy_review_sha256: str,
    data_origin: DataOrigin,
    config: TrainingConfig = DEFAULT_TRAINING_CONFIG,
) -> dict[str, Any]:
    output = external_output(output)
    if output.exists():
        raise CandidateDataError(
            "Training output must be a new private directory outside the repository."
        )
    rows, manifest, private, review = load_acceptance_bundle(
        bundle,
        manifest_sha256=manifest_sha256,
        privacy_review=privacy_review,
        privacy_review_sha256=privacy_review_sha256,
        data_origin=data_origin,
    )
    result = train_acceptance(rows, config)
    is_accumulated = manifest["dataset_version"] == accumulated.DATASET_VERSION
    report = {
        **result.report,
        "generated_at": datetime.now(UTC).isoformat(),
        "contracts": {
            key: manifest[key]
            for key in (
                "dataset_version",
                "target_name",
                "target_version",
                "evidence_version",
                "feature_version",
                "category_taxonomy_version",
                "data_origin",
            )
        },
        "target_definition": (
            "Explicit human acceptance (1) versus explicit rejection or intentional use (0), "
            + (
                "conditional on accumulated rule eligibility."
                if is_accumulated
                else "conditional on individual rule eligibility."
            )
        ),
        "versions": {
            "python": platform.python_version(),
            "sklearn": sklearn.__version__,
            "joblib": joblib.__version__,
        },
        "dataset_sha256": manifest["dataset_sha256"],
        "manifest_sha256": manifest_sha256,
        "privacy_review_sha256": privacy_review_sha256,
        "quality_checks": manifest["minimum_technical_checks"],
        "source_registry_sha256": manifest["source_registry_sha256"],
        "privacy_review_required_before_reuse": True,
        "authorization_expires_at": review.expires_at.isoformat(),
    }
    report_bytes = _json_bytes(report)
    artifact_type = AccumulatedArtifact if is_accumulated else AcceptanceArtifact
    artifact = artifact_type.model_validate(
        {
            "artifact_version": accumulated.ARTIFACT_VERSION
            if is_accumulated
            else acceptance.ARTIFACT_VERSION,
            "target_name": acceptance.TARGET_NAME,
            "target_version": acceptance.TARGET_VERSION,
            "dataset_version": manifest["dataset_version"],
            "evidence_version": manifest["evidence_version"],
            "feature_version": manifest["feature_version"],
            "data_origin": data_origin,
            "operational_activation_allowed": False,
            "dataset_sha256": manifest["dataset_sha256"],
            "report_sha256": hashlib.sha256(report_bytes).hexdigest(),
            "feature_names": accumulated.FEATURE_NAMES if is_accumulated else FEATURE_NAMES,
            "category_taxonomy_version": CURRENT_CATEGORY_TAXONOMY.value,
            "sklearn_version": sklearn.__version__,
            "classifier_type": CLASSIFIER_TYPE,
            "positive_class": 1,
            "threshold": config.threshold,
            "pipeline": result.pipeline,
        }
    )
    temporary = Path(tempfile.mkdtemp(prefix=".acceptance-", dir=output.parent))
    _restrict_permissions(temporary, 0o700)
    lock_path = output.parent / f".{output.name}.training.lock"
    try:
        (temporary / "report.json").write_bytes(report_bytes)
        (temporary / "provenance.private.json").write_bytes(private)
        joblib.dump(artifact.model_dump(), temporary / "candidate.joblib", compress=3)
        candidate_hash = hashlib.sha256((temporary / "candidate.joblib").read_bytes()).hexdigest()
        candidate_manifest = {
            "artifact_version": artifact.artifact_version,
            "data_origin": data_origin,
            "operational_activation_allowed": False,
            "production_approved": False,
            "generated_at": report["generated_at"],
            "dataset_sha256": manifest["dataset_sha256"],
            "source_manifest_sha256": manifest_sha256,
            "report_sha256": artifact.report_sha256,
            "artifact_sha256": candidate_hash,
            "provenance_sha256": manifest["provenance_sha256"],
            "privacy_review_sha256": privacy_review_sha256,
        }
        if is_accumulated:
            candidate_manifest["source_registry_sha256"] = manifest["source_registry_sha256"]
        (temporary / "manifest.json").write_bytes(_json_bytes(candidate_manifest))
        for path in temporary.iterdir():
            _restrict_permissions(path, 0o600)
        if datetime.now(UTC) >= review.expires_at:
            raise CandidateDataError("Privacy authorization expired during training.")
        lock = os.open(lock_path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        try:
            external_output(output)
            if output.exists():
                raise CandidateDataError("Training output already exists.")
            os.rename(temporary, output)
        finally:
            os.close(lock)
            lock_path.unlink()
        return candidate_manifest
    finally:
        if temporary.exists():
            shutil.rmtree(temporary)
