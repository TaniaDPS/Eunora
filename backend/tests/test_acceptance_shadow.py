"""Synthetic fixtures for the versioned offline contract and fail-closed loader."""

from datetime import UTC, datetime, timedelta
from unittest.mock import Mock

import pytest

from app.core.config import Settings
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml import acceptance, accumulated, shadow_artifact
from app.ml.acceptance import AccumulatedAcceptanceRow
from app.ml.acceptance_training import prepare_acceptance
from app.ml.candidate import CandidateDataError
from app.ml.export import export_candidate_bundle
from app.ml.offline import load_acceptance_bundle, train_bundle
from app.ml.training import TrainingConfig, TrainingDataError
from app.services.consents import acceptance_notice_versions
from app.services.training_dataset import ExtractionResult
from tests.acceptance_support import acceptance_rows
from tests.test_acceptance_training import sha, write


def evidence():
    now = datetime.now(UTC)
    start = now - timedelta(minutes=5)
    return accumulated.RuleEvidence(
        "focus_session",
        "study",
        "focus_session",
        start,
        now,
        now,
        300,
        ((None, start, now, "video", 300, 1, True),),
        ((start, now),),
    ).snapshot(1)


def test_shadow_is_disabled_by_default(monkeypatch):
    monkeypatch.delenv("ML_SHADOW_ENABLED", raising=False)
    configured = Settings(_env_file=None)
    assert configured.ml_shadow_enabled is False
    assert configured.ml_shadow_model_dir is None
    assert configured.ml_shadow_release_sha256 is None


@pytest.mark.parametrize("change", [{"debug": 1}, {"window_count": True}, {"covered_seconds": 299}])
def test_predictor_validation_fails_closed(change):
    with pytest.raises(CandidateDataError):
        accumulated.feature_values({**evidence().predictors(), **change})


async def test_v2_bundle_training_keeps_ordered_inputs_and_synthetic_cannot_load(
    tmp_path, monkeypatch
):
    inputs = evidence().predictors()
    rows = [
        AccumulatedAcceptanceRow(row.group_key, row.evidence_key, inputs, row.intervention_accepted)
        for row in acceptance_rows()
    ]

    async def extract():
        for row in rows:
            yield ExtractionResult(row=row, subject_digest=row.group_key)

    bundle = tmp_path / "bundle"
    config = TrainingConfig(rf_n_estimators=8)
    manifest = await export_candidate_bundle(
        extract(),
        bundle,
        acceptance_origin="synthetic",
        source_registry_sha256="a" * 64,
        accumulated_features=True,
    )
    review = tmp_path / "review.json"
    write(
        review,
        {
            "version": "eunora-offline-privacy-review-v2",
            "manifest_sha256": sha(bundle / "manifest.json"),
            "dataset_sha256": manifest["dataset_sha256"],
            "source_registry_sha256": manifest["source_registry_sha256"],
            "consent_notice_versions": acceptance_notice_versions(accumulated_features=True),
            "reviewed_at": datetime.now(UTC).isoformat(),
            "expires_at": (datetime.now(UTC) + timedelta(minutes=5)).isoformat(),
            "authorized": True,
            "restricted_subjects": [],
        },
    )
    args = {
        "manifest_sha256": sha(bundle / "manifest.json"),
        "privacy_review": review,
        "privacy_review_sha256": sha(review),
        "data_origin": "synthetic",
    }
    loaded, _, _, _ = load_acceptance_bundle(bundle, **args)
    matrix, groups, plan = prepare_acceptance(loaded, config)
    assert matrix.feature_names == accumulated.FEATURE_NAMES
    assert matrix.rows[0] == accumulated.feature_values(inputs)
    assert set(groups[i] for i in plan.train_indices).isdisjoint(
        groups[i] for i in plan.holdout_indices
    )
    with pytest.raises(TrainingDataError, match="cannot be mixed"):
        prepare_acceptance([rows[0], acceptance_rows()[0]], config)
    with pytest.raises(TrainingDataError, match="both acceptance classes"):
        prepare_acceptance([rows[0]], config)
    output = tmp_path / "candidate"
    exported = train_bundle(bundle, output, config=config, **args)
    assert exported["artifact_version"] == accumulated.ARTIFACT_VERSION
    assert exported["data_origin"] == "synthetic"
    assert exported["operational_activation_allowed"] is False
    released = write_release(output)
    deserialize = Mock()
    monkeypatch.setattr(shadow_artifact.joblib, "load", deserialize)
    with pytest.raises(CandidateDataError, match="provenance"):
        shadow_artifact.load_shadow_model(output, released)
    deserialize.assert_not_called()


def write_release(folder):
    write(
        folder / "release.json",
        {
            "version": "eunora-acceptance-shadow-release-v1",
            "candidate_manifest_sha256": sha(folder / "manifest.json"),
            "consent_notice_versions": acceptance_notice_versions(accumulated_features=True),
            "reviewed_at": datetime.now(UTC).isoformat(),
            "expires_at": (datetime.now(UTC) + timedelta(minutes=5)).isoformat(),
            "shadow_authorized": True,
        },
    )
    return sha(folder / "release.json")


@pytest.mark.parametrize(
    "case", ["release_hash", "candidate_hash", "legacy", "report", "provenance"]
)
def test_loader_checks_approval_contract_and_hashes_before_deserializing(
    tmp_path, monkeypatch, case
):
    provenance = {
        "manifest_sha256": "b" * 64,
        "source_registry_sha256": "c" * 64,
        "dataset_sha256": "d" * 64,
        "privacy_review_sha256": "e" * 64,
    }
    write(
        tmp_path / "report.json",
        {
            **provenance,
            "official_candidate": "random_forest",
            "contracts": {
                "dataset_version": accumulated.DATASET_VERSION,
                "target_name": acceptance.TARGET_NAME,
                "target_version": acceptance.TARGET_VERSION,
                "evidence_version": accumulated.EVIDENCE_VERSION,
                "feature_version": accumulated.FEATURE_VERSION,
                "category_taxonomy_version": CURRENT_CATEGORY_TAXONOMY.value,
                "data_origin": "verified_real",
            },
        },
    )
    write(
        tmp_path / "manifest.json",
        {
            "artifact_version": (
                "eunora-acceptance-rf-artifact-v1"
                if case == "legacy"
                else accumulated.ARTIFACT_VERSION
            ),
            "generated_at": (datetime.now(UTC) - timedelta(seconds=1)).isoformat(),
            "data_origin": "verified_real",
            "production_approved": False,
            "operational_activation_allowed": False,
            "source_manifest_sha256": provenance.pop("manifest_sha256"),
            **provenance,
            "report_sha256": sha(tmp_path / "report.json"),
            "artifact_sha256": "a" * 64,
            "provenance_sha256": "f" * 64,
        }
        | ({"source_registry_sha256": "f" * 64} if case == "provenance" else {}),
    )
    pinned = write_release(tmp_path)
    if case == "report":
        (tmp_path / "report.json").write_bytes(b"corrupt report")
    (tmp_path / "candidate.joblib").write_bytes(b"corrupt candidate fixture")
    if case == "release_hash":
        pinned = "f" * 64
    deserialize = Mock()
    monkeypatch.setattr(shadow_artifact.joblib, "load", deserialize)
    with pytest.raises(CandidateDataError):
        shadow_artifact.load_shadow_model(tmp_path, pinned)
    deserialize.assert_not_called()
