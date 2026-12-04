"""Synthetic mechanics only; these results do not validate a real-world model."""

import hashlib
import json
import sys
from dataclasses import replace
from datetime import UTC, datetime, timedelta

import pytest
from pydantic import ValidationError
from sklearn.metrics import average_precision_score

from app.ml import acceptance
from app.ml.acceptance_training import prepare_acceptance, train_acceptance
from app.ml.artifact import ModelArtifact, ModelArtifactError, load_model_artifact
from app.ml.candidate import CandidateDataError
from app.ml.export import export_candidate_bundle
from app.ml.offline import load_acceptance_bundle, notice_versions, train_bundle
from app.ml.training import TrainingConfig, TrainingDataError
from app.services.training_dataset import ExtractionResult
from scripts import train_acceptance_model as cli
from tests.acceptance_support import acceptance_rows

CONFIG = TrainingConfig(n_splits=3, rf_n_estimators=8)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write(path, data):
    path.write_text(json.dumps(data), encoding="utf-8")


@pytest.fixture
async def bundle(tmp_path):
    async def results():
        for row in acceptance_rows():
            yield ExtractionResult(row=row, subject_digest=row.group_key)

    path = tmp_path / "bundle"
    await export_candidate_bundle(
        results(), path, acceptance_origin="synthetic", source_registry_sha256="a" * 64
    )
    manifest = json.loads((path / "manifest.json").read_bytes())
    review = tmp_path / "review.json"
    write(
        review,
        {
            "version": "eunora-offline-privacy-review-v2",
            "manifest_sha256": sha(path / "manifest.json"),
            "dataset_sha256": manifest["dataset_sha256"],
            "source_registry_sha256": "a" * 64,
            "consent_notice_versions": notice_versions(),
            "reviewed_at": datetime.now(UTC).isoformat(),
            "expires_at": (datetime.now(UTC) + timedelta(minutes=10)).isoformat(),
            "authorized": True,
            "restricted_subjects": [],
        },
    )
    return path, review


def kwargs(bundle):
    path, review = bundle
    return dict(
        manifest_sha256=sha(path / "manifest.json"),
        privacy_review=review,
        privacy_review_sha256=sha(review),
        data_origin="synthetic",
    )


def test_group_split_no_leakage_reproducibility_and_three_models():
    rows = acceptance_rows()
    _, groups, plan = prepare_acceptance(rows, CONFIG)
    assert set(groups[i] for i in plan.train_indices).isdisjoint(
        groups[i] for i in plan.holdout_indices
    )
    for fold in plan.folds:
        assert set(groups[i] for i in fold.train_indices).isdisjoint(
            groups[i] for i in fold.validation_indices
        )
        assert set(fold.train_indices + fold.validation_indices) == set(plan.train_indices)
    first = train_acceptance(rows, CONFIG)
    assert first.report == train_acceptance(rows, CONFIG).report
    assert set(first.report["models"]) == {"majority_class", "random_forest", "logistic_regression"}
    dummy = first.report["models"]["majority_class"]
    labels = [rows[i].intervention_accepted for i in plan.holdout_indices]
    assert dummy["holdout"]["metrics"]["average_precision"] == average_precision_score(
        labels, [0] * len(labels)
    )
    assert dummy["holdout"]["metrics"]["precision"] is None
    assert dummy["cross_validation"]["mean"]["precision"] is None
    assert first.report["official_candidate"] == "random_forest"


@pytest.mark.parametrize("case", ["empty", "single_class", "owners", "duplicates", "class_owners"])
def test_insufficient_data_cannot_train(case):
    rows = acceptance_rows()
    if case == "empty":
        rows = []
    elif case == "single_class":
        rows = [replace(row, intervention_accepted=1) for row in rows]
    elif case == "owners":
        rows = acceptance_rows(owners=2)
    elif case == "duplicates":
        rows.append(rows[0])
    else:
        # Both classes globally, but positives concentrated in one owner.
        rows = [
            replace(row, intervention_accepted=int(row.group_key == rows[0].group_key))
            for row in rows
        ]
    with pytest.raises((TrainingDataError, CandidateDataError)):
        train_acceptance(rows, CONFIG)


async def test_trusted_bundle_training_and_runtime_rejection(bundle, tmp_path, monkeypatch):
    path, _ = bundle
    output = tmp_path / "candidate"
    result = train_bundle(path, output, config=CONFIG, **kwargs(bundle))
    assert result["data_origin"] == "synthetic"
    assert result["operational_activation_allowed"] is False
    assert sha(output / "candidate.joblib") == result["artifact_sha256"]
    report = json.loads((output / "report.json").read_bytes())
    assert report["contracts"]["target_version"] == acceptance.TARGET_VERSION
    from app.core.config import Settings

    configuration = Settings(
        _env_file=None,
        detection_model_path=str(output / "candidate.joblib"),
        detection_model_sha256=result["artifact_sha256"],
    )
    with pytest.raises(ModelArtifactError, match="incompatible"):
        load_model_artifact(configuration)
    with pytest.raises(ValidationError):
        ModelArtifact.model_validate({"artifact_version": acceptance.ARTIFACT_VERSION})
    with pytest.raises(CandidateDataError):
        train_bundle(path, output, config=CONFIG, **kwargs(bundle))
    assert sha(output / "candidate.joblib") == result["artifact_sha256"]
    monkeypatch.setattr(
        sys,
        "argv",
        [
            "train",
            "--bundle",
            str(path),
            "--manifest-sha256",
            sha(path / "manifest.json"),
            "--privacy-review",
            str(bundle[1]),
            "--privacy-review-sha256",
            sha(bundle[1]),
            "--data-origin",
            "synthetic",
            "--validate-only",
        ],
    )
    assert cli.main() == 0


@pytest.mark.parametrize(
    "change",
    [
        "hash",
        "target",
        "origin",
        "aggregates",
        "provenance",
        "authorization",
        "revoked",
        "notice",
        "stale_review",
        "expired_review",
        "missing_manifest_binding",
        "legacy_privacy_review",
        "row_version",
        "extra_feature",
        "invalid_feature",
        "duplicate_evidence",
    ],
)
async def test_manifest_integrity_and_authorization_rejection(bundle, tmp_path, change):
    path, review_path = bundle
    manifest_path = path / "manifest.json"
    manifest = json.loads(manifest_path.read_bytes())
    review = json.loads(review_path.read_bytes())
    if change == "hash":
        (path / "dataset.jsonl").write_bytes(b"tampered")
    elif change == "target":
        manifest["target_name"] = "is_divergent"
    elif change == "origin":
        manifest["data_origin"] = "verified_real"
    elif change == "aggregates":
        manifest["included_samples"] += 1
    elif change == "provenance":
        (path / "provenance.private.json").write_bytes(b"{}")
    elif change == "authorization":
        review["authorized"] = False
    elif change == "revoked":
        provenance = json.loads((path / "provenance.private.json").read_bytes())
        review["restricted_subjects"] = [next(iter(provenance["subjects"]))]
    elif change == "notice":
        review["consent_notice_versions"]["model_training"] = "outdated"
    elif change == "stale_review":
        review["reviewed_at"] = "2000-01-01T00:00:00Z"
    elif change == "expired_review":
        review["expires_at"] = "2000-01-01T00:00:00Z"
    elif change == "missing_manifest_binding":
        review.pop("manifest_sha256")
    elif change == "legacy_privacy_review":
        review["version"] = "eunora-offline-privacy-review-v1"
    else:
        rows = [json.loads(line) for line in (path / "dataset.jsonl").read_bytes().splitlines()]
        if change == "row_version":
            rows[0]["evidence_version"] = "accumulated"
        elif change == "extra_feature":
            rows[0]["detection_score"] = 1.0
        elif change == "invalid_feature":
            rows[0]["opening_count"] = True
        else:
            rows[1]["evidence_key"] = rows[0]["evidence_key"]
        (path / "dataset.jsonl").write_text(
            "\n".join(json.dumps(row) for row in rows) + "\n", encoding="utf-8"
        )
        manifest["dataset_sha256"] = review["dataset_sha256"] = sha(path / "dataset.jsonl")
    write(manifest_path, manifest)
    if change != "missing_manifest_binding":
        # Keep unrelated rejection cases bound to the manifest under test so
        # they continue exercising their original checks, beyond the new pin.
        review["manifest_sha256"] = sha(manifest_path)
    write(review_path, review)
    with pytest.raises((CandidateDataError, TrainingDataError)):
        train_bundle(path, tmp_path / "rejected", config=CONFIG, **kwargs(bundle))
    assert not (tmp_path / "rejected").exists()


async def test_incomplete_export_cannot_bypass_trainer(tmp_path, monkeypatch):
    async def results():
        for row in acceptance_rows(owners=1):
            yield ExtractionResult(row=row, subject_digest=row.group_key)

    path = tmp_path / "incomplete"
    manifest = await export_candidate_bundle(
        results(),
        path,
        allow_incomplete=True,
        acceptance_origin="synthetic",
        source_registry_sha256="a" * 64,
    )
    assert manifest["minimum_technical_checks_passed"] is False
    review = tmp_path / "review.json"
    write(
        review,
        {
            "version": "eunora-offline-privacy-review-v2",
            "manifest_sha256": sha(path / "manifest.json"),
            "authorized": True,
            "dataset_sha256": manifest["dataset_sha256"],
            "source_registry_sha256": "a" * 64,
            "reviewed_at": datetime.now(UTC).isoformat(),
            "expires_at": (datetime.now(UTC) + timedelta(minutes=10)).isoformat(),
            "restricted_subjects": [],
            "consent_notice_versions": notice_versions(),
        },
    )
    monkeypatch.setattr(
        sys,
        "argv",
        [
            "train",
            "--bundle",
            str(path),
            "--output",
            str(tmp_path / "output"),
            "--manifest-sha256",
            sha(path / "manifest.json"),
            "--privacy-review",
            str(review),
            "--privacy-review-sha256",
            sha(review),
            "--data-origin",
            "synthetic",
        ],
    )
    assert cli.main() == 2
    assert not (tmp_path / "output").exists()


async def test_loader_requires_trusted_manifest_hash(bundle):
    options = kwargs(bundle)
    options["manifest_sha256"] = "0" * 64
    with pytest.raises(CandidateDataError):
        load_acceptance_bundle(bundle[0], **options)


@pytest.mark.parametrize("change", ["reassociate_groups", "replace_subject_digest"])
async def test_privacy_review_cannot_be_reused_with_different_private_provenance(bundle, change):
    path, review_path = bundle
    original_dataset_hash = sha(path / "dataset.jsonl")
    original_review_hash = sha(review_path)
    original_options = kwargs(bundle)
    # Establish that the original review authorizes its exact bundle.
    assert load_acceptance_bundle(path, **original_options)[0]
    sidecar_path = path / "provenance.private.json"
    provenance = json.loads(sidecar_path.read_bytes())
    subjects = provenance["subjects"]
    first, second = list(subjects)[:2]
    if change == "reassociate_groups":
        subjects[first], subjects[second] = subjects[second], subjects[first]
    else:
        subjects[hashlib.sha256(b"synthetic-rekeyed-subject").hexdigest()] = subjects.pop(first)
    write(sidecar_path, provenance)
    manifest_path = path / "manifest.json"
    manifest = json.loads(manifest_path.read_bytes())
    manifest["provenance_sha256"] = sha(sidecar_path)
    write(manifest_path, manifest)
    # Even with a trusted hash for another internally consistent manifest,
    # identical dataset bytes and the same source registry cannot reuse review.
    assert sha(path / "dataset.jsonl") == original_dataset_hash
    assert sha(review_path) == original_review_hash
    with pytest.raises(CandidateDataError, match="does not authorize this manifest"):
        load_acceptance_bundle(path, **kwargs(bundle))
    # The alternate bundle passes every other validation once explicitly
    # reviewed; this isolates the missing binding rather than file corruption.
    review = json.loads(review_path.read_bytes())
    review["manifest_sha256"] = sha(manifest_path)
    write(review_path, review)
    assert load_acceptance_bundle(path, **kwargs(bundle))[0]
