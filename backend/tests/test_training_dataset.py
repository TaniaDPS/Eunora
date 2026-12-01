import hashlib
import hmac
import json
from contextlib import nullcontext
from copy import deepcopy
from datetime import timedelta
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, PropertyMock
from uuid import UUID, uuid4

import numpy as np
import pytest
from pydantic import SecretStr
from sqlalchemy import create_engine, delete, event
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import Session

from app.db.base import Base
from app.domain.enums import (
    ConsentAction,
    ConsentType,
    FeedbackRating,
    InterventionStatus,
)
from app.main import app
from app.ml import dataset
from app.ml.candidate import CANDIDATE_FIELDS, CandidateDataError, CandidateRow, Pseudonymizer
from app.ml.dataset import (
    FEATURE_NAMES,
    FEATURE_VERSION,
    DatasetMetadata,
    ExcludedSample,
    ExclusionReason,
    FeatureRecord,
    TrainingSample,
    build_features,
    validate_feature_snapshot,
)
from app.ml.export import CandidateQualityError, export_candidate_bundle
from app.models import (
    AnonymousProfile,
    ConsentEvent,
    InterventionFeedback,
    InterventionResponseEvent,
    UsageMetric,
)
from app.services.random_forest import RandomForestDetectionStrategy
from app.services.training_dataset import ExtractionExclusion, ExtractionResult, iter_candidate_rows
from scripts import export_training_dataset as command
from tests.dataset_support import AS_OF, CAPTURED, candidate_entities
from tests.test_ml_dataset import feature_input
from tests.test_old_metrics import NOW, metric_payload
from tests.test_old_metrics import metric_client as metric_client

SECRET = SecretStr("synthetic-unit-secret-0123456789-abcdef")


@pytest.fixture
def store():
    engine = create_engine("sqlite://")

    @event.listens_for(engine, "connect")
    def foreign_keys(connection, _):
        connection.execute("PRAGMA foreign_keys=ON")

    Base.metadata.create_all(engine)
    with Session(engine, expire_on_commit=False) as session:
        yield session
    engine.dispose()


@pytest.fixture
def harness(store):
    db = AsyncMock(spec=AsyncSession)
    db.execute.side_effect = store.execute
    db.scalar.side_effect = store.scalar
    db.no_autoflush = nullcontext()
    entities = candidate_entities(metric_id=UUID(int=1))
    store.add_all([entities.profile, *entities.consents, entities.metric, entities.intervention])
    store.commit()
    return SimpleNamespace(db=db, store=store, **vars(entities))


async def extract(h, **kwargs):
    h.store.commit()
    return [
        result
        async for result in iter_candidate_rows(h.db, Pseudonymizer(SECRET), as_of=AS_OF, **kwargs)
    ]


def test_snapshot_exact_allowlist_and_roundtrip():
    record = build_features(feature_input(opening_count=None))
    assert isinstance(record, FeatureRecord)
    assert tuple(record.to_dict()) == FEATURE_NAMES
    assert validate_feature_snapshot(json.loads(json.dumps(record.to_dict()))) == record
    assert record.opening_count_missing == 1
    assert record.opening_count == 0


@pytest.mark.parametrize("value", [None, [], {}, "private-text"])
def test_snapshot_invalid_shape(value):
    assert isinstance(validate_feature_snapshot(value), ExcludedSample)


@pytest.mark.parametrize(
    "field,value",
    [
        ("opening_count", True),
        ("opening_count", 1.1),
        ("opening_count", "1"),
        ("opening_count", -1),
        ("opening_count", 10**400),
        ("observed_window_ratio", float("inf")),
        ("observed_window_ratio", float("nan")),
        ("observed_window_ratio", 1),
        ("observed_window_ratio", "0.5"),
        ("declared_category", "unknown"),
        ("observed_category", "private-text"),
        ("context_type", "none"),
        ("is_weekend", 2),
        ("is_weekend", False),
        ("categories_match", 1),
        ("window_duration_seconds", 0),
        ("observed_duration_seconds", 1201),
        ("planned_duration_seconds", 0),
        ("local_hour_sin", 1.1),
    ],
)
def test_snapshot_rejects_invalid_types_nonfinite_and_inconsistent_values(field, value):
    record = build_features(feature_input())
    assert isinstance(record, FeatureRecord)
    assert isinstance(validate_feature_snapshot(record.to_dict() | {field: value}), ExcludedSample)


@pytest.mark.parametrize("name", ["profile_id", "detection_score", "feedback", "private_text"])
def test_snapshot_forbids_extra_fields(name):
    record = build_features(feature_input())
    assert isinstance(
        validate_feature_snapshot(record.to_dict() | {name: "private"}), ExcludedSample
    )


async def test_new_metric_uses_be_s16_and_keeps_snapshot_private(metric_client, monkeypatch):
    h = metric_client
    build = Mock(wraps=dataset.build_features)
    monkeypatch.setattr(dataset, "build_features", build)
    response = await h.client.post(
        "/api/v1/usage-metrics",
        json=metric_payload(NOW, intention_id=str(h.intention.id), opening_count=None),
    )
    assert response.status_code == 201
    stored = next(
        call.args[0] for call in h.db.add.call_args_list if isinstance(call.args[0], UsageMetric)
    )
    assert build.called
    assert stored.feature_version == FEATURE_VERSION
    assert tuple(stored.feature_snapshot) == FEATURE_NAMES
    assert stored.feature_snapshot == build_features(build.call_args.args[0]).to_dict()
    assert not any(name.startswith("feature_") for name in response.json()["metric"])
    original = deepcopy(stored.feature_snapshot)
    preference = h.db.get.return_value
    preference.time_zone = "Asia/Tokyo"
    assert stored.feature_snapshot == original
    assert validate_feature_snapshot(original).to_dict() == original
    assert not any(
        name.startswith("feature_")
        for name in app.openapi()["components"]["schemas"]["UsageMetricRead"]["properties"]
    )


async def test_missing_timezone_is_excluded_without_inventing_utc(metric_client):
    h = metric_client
    h.db.get.return_value = None
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )
    assert response.status_code == 201
    stored = next(
        call.args[0] for call in h.db.add.call_args_list if isinstance(call.args[0], UsageMetric)
    )
    assert stored.feature_snapshot is None
    assert stored.feature_exclusion_reason == "invalid_context"


async def test_valid_consent_and_canonical_final_response(harness):
    h = harness
    for index, action in enumerate((InterventionStatus.POSTPONED, InterventionStatus.ACCEPTED)):
        h.store.add(
            InterventionResponseEvent(
                id=uuid4(),
                profile_id=h.profile.id,
                intervention_id=h.intervention.id,
                client_response_id=uuid4(),
                action=action,
                responded_at=CAPTURED + timedelta(minutes=index),
            )
        )
    results = await extract(h)
    assert len(results) == 1
    assert results[0].row.sample.is_divergent == 1
    assert results[0].row.group_key == Pseudonymizer(SECRET).group_key(h.profile.id)
    h.db.commit.assert_not_called()
    h.db.add.assert_not_called()
    h.db.flush.assert_not_called()


@pytest.mark.parametrize("kind", [ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING])
@pytest.mark.parametrize(
    "change,reason",
    [
        ("missing", "insufficient_consent"),
        ("revoked", "revoked_consent"),
        ("outdated", "outdated_consent"),
        ("late_grant", "insufficient_consent"),
        ("revoked_at_capture", "revoked_consent"),
    ],
)
async def test_both_consents_required_at_capture_and_export(harness, kind, change, reason):
    h = harness
    consent = next(c for c in h.consents if c.consent_type == kind)
    if change == "missing":
        h.store.delete(consent)
    elif change == "revoked":
        h.store.add(
            ConsentEvent(
                profile_id=h.profile.id,
                consent_type=kind,
                action=ConsentAction.REVOKED,
                notice_version=consent.notice_version,
                occurred_at=CAPTURED + timedelta(minutes=1),
            )
        )
    elif change == "outdated":
        consent.notice_version = "previous-v0"
    elif change == "late_grant":
        consent.occurred_at = CAPTURED + timedelta(minutes=1)
    else:
        consent.action = ConsentAction.REVOKED
        h.store.add(
            ConsentEvent(
                profile_id=h.profile.id,
                consent_type=kind,
                action=ConsentAction.GRANTED,
                notice_version=consent.notice_version,
                occurred_at=CAPTURED + timedelta(minutes=1),
            )
        )
    results = await extract(h)
    assert results == [ExtractionResult(exclusion=reason)]


async def test_privacy_alone_does_not_authorize_training(harness):
    h = harness
    h.store.execute(delete(ConsentEvent))
    h.store.add(
        ConsentEvent(
            profile_id=h.profile.id,
            consent_type=ConsentType.PRIVACY_NOTICE,
            action=ConsentAction.ACKNOWLEDGED,
            notice_version="privacy-v1",
            occurred_at=CAPTURED,
        )
    )
    assert (await extract(h))[0].exclusion == ExclusionReason.INSUFFICIENT_CONSENT


async def test_private_withdrawal_prevents_reintroducing_old_samples_after_regrant(harness):
    h = harness
    version = next(
        c.notice_version for c in h.consents if c.consent_type == ConsentType.MODEL_TRAINING
    )
    h.store.add(
        ConsentEvent(
            profile_id=h.profile.id,
            consent_type=ConsentType.MODEL_TRAINING,
            action=ConsentAction.REVOKED,
            notice_version=version,
            occurred_at=CAPTURED + timedelta(minutes=1),
        )
    )
    h.store.add(
        ConsentEvent(
            profile_id=h.profile.id,
            consent_type=ConsentType.MODEL_TRAINING,
            action=ConsentAction.GRANTED,
            notice_version=version,
            occurred_at=CAPTURED + timedelta(minutes=2),
        )
    )
    assert (await extract(h))[0].exclusion == ExtractionExclusion.REVOKED_CONSENT


async def test_private_provenance_is_separate_from_candidate_dataset(harness, tmp_path):
    from app.services.privacy import subject_digest

    h = harness
    output = tmp_path / "candidate"
    await export_candidate_bundle(stream(await extract(h)), output, allow_incomplete=True)
    private = json.loads((output / "provenance.private.json").read_text())
    assert subject_digest(h.profile.id) in private["subjects"]
    public = (output / "dataset.jsonl").read_text() + (output / "manifest.json").read_text()
    assert subject_digest(h.profile.id) not in public
    assert str(h.profile.id) not in public


async def test_other_owner_consents_never_authorize_metric(harness):
    h = harness
    other = AnonymousProfile()
    h.store.add(other)
    h.store.flush()
    for consent in h.consents:
        consent.profile_id = other.id
    assert (await extract(h))[0].exclusion == ExclusionReason.INSUFFICIENT_CONSENT


async def test_deleted_profile_has_no_rows(harness):
    h = harness
    h.store.execute(delete(AnonymousProfile).where(AnonymousProfile.id == h.profile.id))
    assert await extract(h) == []


@pytest.mark.parametrize(
    "change,reason",
    [
        ("legacy", "missing_snapshot"),
        ("version", "incompatible_feature_version"),
        ("invalid", "invalid_snapshot"),
        ("context", "invalid_context"),
        ("taxonomy", "unsupported_taxonomy"),
        ("intervention", "no_intervention"),
    ],
)
async def test_snapshot_and_relationship_exclusions(harness, change, reason):
    h = harness
    if change == "legacy":
        h.metric.feature_snapshot = h.metric.feature_version = None
    elif change == "version":
        h.metric.feature_version = "unsupported-features-v0"
    elif change == "invalid":
        h.metric.feature_snapshot = h.metric.feature_snapshot | {"opening_count": "1"}
    elif change == "context":
        h.metric.feature_snapshot = None
        h.metric.feature_exclusion_reason = "invalid_context"
    elif change == "taxonomy":
        h.metric.category_taxonomy_version = "unknown-v0"
    else:
        h.store.delete(h.intervention)
    assert (await extract(h))[0].exclusion == reason


@pytest.mark.parametrize(
    "status,rating,false_positive,label,reason",
    [
        ("accepted", None, False, 1, None),
        ("pending", "useful", False, 1, None),
        ("intentional_use", None, False, 0, None),
        ("pending", "incorrect", False, 0, None),
        ("pending", "not_useful", True, 0, None),
        ("pending", "not_useful", False, None, "ambiguous_label"),
        ("pending", None, False, None, "no_human_signal"),
        ("postponed", None, False, None, "no_human_signal"),
        ("accepted", "incorrect", False, None, "conflicting_user_signals"),
        ("intentional_use", "useful", False, None, "conflicting_user_signals"),
        ("accepted", "useful", True, None, "conflicting_user_signals"),
    ],
)
async def test_human_label_contract(harness, status, rating, false_positive, label, reason):
    h = harness
    h.intervention.status = InterventionStatus(status)
    if rating:
        h.store.add(
            InterventionFeedback(
                profile_id=h.profile.id,
                intervention_id=h.intervention.id,
                rating=FeedbackRating(rating),
                false_positive=false_positive,
            )
        )
    (result,) = await extract(h)
    assert result.exclusion == reason
    assert (result.row.sample.is_divergent if result.row else None) == label


@pytest.mark.parametrize("relation", ["intervention", "feedback"])
async def test_cross_owner_human_signals_are_not_joined(harness, relation):
    h = harness
    other = AnonymousProfile()
    h.store.add(other)
    h.store.flush()
    if relation == "intervention":
        h.intervention.profile_id = other.id
        reason = "no_intervention"
    else:
        h.intervention.status = InterventionStatus.PENDING
        h.store.add(
            InterventionFeedback(
                profile_id=other.id,
                intervention_id=h.intervention.id,
                rating=FeedbackRating.USEFUL,
                false_positive=False,
            )
        )
        reason = "no_human_signal"
    assert (await extract(h))[0].exclusion == reason


async def test_keyset_pagination_is_stable_and_has_no_duplicates(harness):
    h = harness
    for index in (5, 3, 2, 4):
        e = candidate_entities(metric_id=UUID(int=index), profile=h.profile)
        h.store.add_all([e.metric, e.intervention])
    first = await extract(h, batch_size=2)
    second = await extract(h, batch_size=3)
    assert len(first) == len(second) == 5
    assert [r.row.to_dict() for r in first] == [r.row.to_dict() for r in second]
    assert len({r.row.group_key for r in first}) == 1


def test_pseudonyms_are_secret_keyed_versioned_and_redacted():
    owner = uuid4()
    pseudo = Pseudonymizer(SECRET)
    other = Pseudonymizer(SecretStr("different-synthetic-key-0123456789abcdef"))
    assert pseudo.group_key(owner) == pseudo.group_key(owner)
    assert pseudo.group_key(owner) != pseudo.group_key(uuid4())
    assert pseudo.group_key(owner) != other.group_key(owner)
    assert str(owner) not in pseudo.group_key(owner)
    assert SECRET.get_secret_value() not in repr(pseudo)
    expected = hmac.new(
        SECRET.get_secret_value().encode(),
        f"{dataset.DATASET_NAME}\0{dataset.DATASET_VERSION}\0{owner}".encode(),
        hashlib.sha256,
    ).hexdigest()
    assert pseudo.group_key(owner) == expected
    short = "synthetic-short-secret"
    with pytest.raises(CandidateDataError) as error:
        Pseudonymizer(SecretStr(short))
    assert short not in str(error.value)


def test_candidate_fields_and_values_do_not_leak_private_data(harness):
    h = harness
    sample = TrainingSample(
        validate_feature_snapshot(h.metric.feature_snapshot), 1, DatasetMetadata()
    )
    row = CandidateRow(Pseudonymizer(SECRET).group_key(h.profile.id), sample).to_dict()
    assert tuple(row) == CANDIDATE_FIELDS
    text = json.dumps(row)
    for value in (
        str(h.profile.id),
        str(h.metric.id),
        str(h.intervention.id),
        str(h.metric.client_metric_id),
        h.metric.payload_fingerprint,
        h.intervention.message,
        SECRET.get_secret_value(),
        h.metric.detection_reason,
    ):
        assert value not in text
    assert set(row) == {
        "group_key",
        *FEATURE_NAMES,
        "is_divergent",
        "dataset_version",
        "feature_version",
        "category_taxonomy_version",
    }


@pytest.mark.parametrize(
    "version,snapshot,reason",
    [
        (None, {}, None),
        (FEATURE_VERSION, None, None),
        (None, None, "invalid_context"),
        (FEATURE_VERSION, {}, "invalid_context"),
        (FEATURE_VERSION, None, "uncontrolled"),
        ("", {}, None),
    ],
)
def test_snapshot_pair_constraint(harness, version, snapshot, reason):
    h = harness
    h.metric.feature_version = version
    h.metric.feature_snapshot = snapshot
    h.metric.feature_exclusion_reason = reason
    with pytest.raises(IntegrityError):
        h.store.commit()
    h.store.rollback()


def rows(*, owners=6, labels=(0, 1)):
    record = build_features(feature_input())
    for owner in range(owners):
        key = Pseudonymizer(SECRET).group_key(UUID(int=owner))
        for label in labels:
            yield ExtractionResult(
                row=CandidateRow(key, TrainingSample(record, label, DatasetMetadata()))
            )


async def stream(values):
    for value in values:
        yield value


async def test_bundle_hash_manifest_counts_and_determinism(tmp_path, caplog, capsys):
    first, second = tmp_path / "first", tmp_path / "second"
    results = [*rows(), ExtractionResult(exclusion=ExtractionExclusion.MISSING_SNAPSHOT)]
    manifest = await export_candidate_bundle(stream(results), first, generated_at=AS_OF)
    repeated = await export_candidate_bundle(stream(results), second, generated_at=AS_OF)
    assert manifest == repeated
    data = (first / "dataset.jsonl").read_bytes()
    assert data == (second / "dataset.jsonl").read_bytes()
    assert manifest["dataset_sha256"] == hashlib.sha256(data).hexdigest()
    assert manifest == json.loads((first / "manifest.json").read_text())
    assert manifest["examined_records"] == 13
    assert manifest["included_samples"] == 12
    assert manifest["pseudonymous_groups"] == 6
    assert manifest["positive_labels"] == manifest["negative_labels"] == 6
    assert manifest["declared_category_distribution"] == {"study": 12}
    assert manifest["observed_category_distribution"] == {"social": 12}
    assert manifest["context_type_distribution"] == {"intention": 12}
    assert manifest["exclusions"] == {"missing_snapshot": 1}
    assert manifest["minimum_technical_checks_passed"] is True
    for flag in (
        "representative_data_confirmed",
        "production_approved",
        "training_readiness_confirmed",
        "be_s17_partition_verified",
    ):
        assert manifest[flag] is False
    assert SECRET.get_secret_value() not in repr(manifest)
    assert SECRET.get_secret_value().encode() not in data
    assert not caplog.records
    assert capsys.readouterr().out == ""
    for row in data.splitlines():
        assert tuple(json.loads(row)) == CANDIDATE_FIELDS
    assert {p.name for p in tmp_path.iterdir()} == {"first", "second"}


@pytest.mark.parametrize("values", [[], list(rows(labels=(0,))), list(rows(owners=2))])
async def test_quality_failure_publishes_nothing_and_reports_counts(tmp_path, values):
    with pytest.raises(CandidateQualityError) as error:
        await export_candidate_bundle(stream(values), tmp_path / "output")
    assert error.value.manifest["minimum_technical_checks_passed"] is False
    assert error.value.manifest["production_approved"] is False
    assert list(tmp_path.iterdir()) == []
    manifest = await export_candidate_bundle(
        stream(values), tmp_path / "incomplete", allow_incomplete=True
    )
    assert manifest["minimum_technical_checks_passed"] is False


async def test_no_overwrite_without_flag_and_explicit_replacement(tmp_path):
    output = tmp_path / "output"
    await export_candidate_bundle(stream(rows()), output)
    original = (output / "dataset.jsonl").read_bytes()
    with pytest.raises(CandidateDataError, match="overwrite"):
        await export_candidate_bundle(stream(rows(labels=(0,))), output, allow_incomplete=True)
    assert (output / "dataset.jsonl").read_bytes() == original
    await export_candidate_bundle(
        stream(rows(labels=(0,))), output, overwrite=True, allow_incomplete=True
    )
    assert (output / "dataset.jsonl").read_bytes() != original
    assert list(tmp_path.iterdir()) == [output]


async def test_extraction_failure_cleans_temporaries_and_preserves_old_bundle(tmp_path):
    output = tmp_path / "output"
    await export_candidate_bundle(stream(rows()), output)
    original = (output / "dataset.jsonl").read_bytes()

    async def broken():
        yield next(rows())
        raise RuntimeError("private-text internal-uuid " + SECRET.get_secret_value())

    with pytest.raises(CandidateDataError) as error:
        await export_candidate_bundle(broken(), output, overwrite=True)
    assert SECRET.get_secret_value() not in str(error.value)
    assert error.value.__suppress_context__
    assert (output / "dataset.jsonl").read_bytes() == original
    assert list(tmp_path.iterdir()) == [output]


async def test_publish_uses_single_atomic_rename_after_both_files_complete(tmp_path, monkeypatch):
    from app.ml import export

    replace_file = export.os.replace
    calls = []

    def observe(source, target):
        assert {p.name for p in source.iterdir()} == {
            "dataset.jsonl",
            "manifest.json",
            "provenance.private.json",
        }
        calls.append((source, target))
        replace_file(source, target)

    monkeypatch.setattr(export.os, "replace", observe)
    output = tmp_path / "output"
    await export_candidate_bundle(stream(rows()), output)
    assert len(calls) == 1
    assert calls[0][1] == output


async def test_failed_atomic_replace_restores_previous_bundle(tmp_path, monkeypatch):
    from app.ml import export

    output = tmp_path / "output"
    await export_candidate_bundle(stream(rows()), output)
    original = (output / "dataset.jsonl").read_bytes()
    replace_file = export.os.replace
    count = 0

    def fail_second(source, target):
        nonlocal count
        count += 1
        if count == 2:
            raise OSError("synthetic failure")
        replace_file(source, target)

    monkeypatch.setattr(export.os, "replace", fail_second)
    with pytest.raises(CandidateDataError):
        await export_candidate_bundle(stream(rows()), output, overwrite=True)
    assert (output / "dataset.jsonl").read_bytes() == original
    assert list(tmp_path.iterdir()) == [output]


def test_command_requires_explicit_output(monkeypatch):
    monkeypatch.setattr("sys.argv", ["export_training_dataset"])
    with pytest.raises(SystemExit) as error:
        command.main()
    assert error.value.code == 2


def test_command_never_prints_secrets_on_failure(monkeypatch, capsys, tmp_path):
    monkeypatch.setattr("sys.argv", ["export_training_dataset", "--output", str(tmp_path / "out")])
    monkeypatch.delenv("DATASET_HMAC_SECRET", raising=False)
    assert command.main() == 1
    captured = capsys.readouterr()
    assert str(tmp_path) not in captured.err
    assert not captured.out
    assert not list(tmp_path.iterdir())


async def test_snapshot_is_exact_vector_consumed_by_random_forest(metric_client, monkeypatch):
    from app.services import random_forest

    h = metric_client
    pipeline = Mock()
    pipeline.predict_proba.return_value = np.array([[0.25, 0.75]])
    artifact = SimpleNamespace(
        model_version="synthetic-rf-test",
        feature_names=FEATURE_NAMES,
        pipeline=pipeline,
        positive_class=1,
        threshold=0.5,
    )
    monkeypatch.setattr(random_forest, "positive_class_index", lambda *_: 1)
    h.strategy.evaluate.side_effect = RandomForestDetectionStrategy(artifact).evaluate
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )
    assert response.status_code == 201
    stored = next(
        call.args[0] for call in h.db.add.call_args_list if isinstance(call.args[0], UsageMetric)
    )
    assert pipeline.predict_proba.call_args.args[0] == [
        tuple(stored.feature_snapshot[name] for name in FEATURE_NAMES)
    ]


@pytest.mark.parametrize("batch_size", [0, -1, 10_001, True, 1.5])
async def test_invalid_batch_size_is_rejected_without_query(harness, batch_size):
    with pytest.raises(ValueError, match="Batch size"):
        await extract(harness, batch_size=batch_size)
    harness.db.execute.assert_not_called()


async def test_readonly_extraction_does_not_autoflush_pending_changes(harness, monkeypatch):
    h = harness
    pending = AnonymousProfile()
    h.store.add(pending)
    monkeypatch.setattr(
        type(h.db),
        "no_autoflush",
        PropertyMock(side_effect=lambda: h.store.no_autoflush),
        raising=False,
    )
    results = [
        result async for result in iter_candidate_rows(h.db, Pseudonymizer(SECRET), as_of=AS_OF)
    ]
    assert len(results) == 1
    assert pending in h.store.new
    assert pending.id is None


async def test_notice_policy_change_excludes_prior_capture_even_after_reconsent(
    harness, monkeypatch
):
    from app.core.config import settings

    h = harness
    monkeypatch.setattr(settings, "model_training_notice_version", "training-next")
    h.store.add(
        ConsentEvent(
            profile_id=h.profile.id,
            consent_type=ConsentType.MODEL_TRAINING,
            notice_version="training-next",
            action=ConsentAction.GRANTED,
            occurred_at=CAPTURED + timedelta(minutes=1),
        )
    )
    assert (await extract(h))[0].exclusion == "outdated_consent"


async def test_future_consent_event_does_not_rewrite_export_time_state(harness):
    h = harness
    h.store.add(
        ConsentEvent(
            profile_id=h.profile.id,
            consent_type=ConsentType.MODEL_TRAINING,
            notice_version=h.consents[1].notice_version,
            action=ConsentAction.REVOKED,
            occurred_at=AS_OF + timedelta(minutes=1),
        )
    )
    assert (await extract(h))[0].row is not None


async def test_duplicate_defense_and_exclusion_count(harness, tmp_path):
    h = harness
    result = (h.metric, h.intervention.id, InterventionStatus.ACCEPTED, None, None)
    h.db.execute.side_effect = [Mock(all=lambda: [result, result])]
    extracted = [
        value
        async for value in iter_candidate_rows(
            h.db, Pseudonymizer(SECRET), as_of=AS_OF, batch_size=10
        )
    ]
    assert len(extracted) == 2
    assert extracted[0].row is not None
    assert extracted[1].exclusion == "duplicate_row"
    manifest = await export_candidate_bundle(
        stream(extracted), tmp_path / "duplicate", allow_incomplete=True
    )
    assert manifest["exclusions"] == {"duplicate_row": 1}


@pytest.mark.parametrize(
    "malformed",
    [
        ExtractionResult(),
        ExtractionResult(row=next(rows()).row, exclusion=ExtractionExclusion.INVALID_SNAPSHOT),
    ],
)
async def test_malformed_result_is_fail_closed(tmp_path, malformed):
    with pytest.raises(CandidateDataError):
        await export_candidate_bundle(stream([malformed]), tmp_path / "output")
    assert not list(tmp_path.iterdir())


async def test_destination_created_during_extraction_is_not_overwritten(tmp_path):
    output = tmp_path / "output"

    async def concurrent():
        for result in rows():
            yield result
        output.mkdir()
        (output / "unrelated.txt").write_text("keep me")

    with pytest.raises(CandidateDataError):
        await export_candidate_bundle(concurrent(), output, overwrite=True)
    assert (output / "unrelated.txt").read_text() == "keep me"
    assert list(tmp_path.iterdir()) == [output]


async def test_concurrent_export_lock_preserves_existing_owner(tmp_path):
    lock = tmp_path / ".output.export.lock"
    lock.write_text("")
    with pytest.raises(CandidateDataError):
        await export_candidate_bundle(stream(rows()), tmp_path / "output")
    assert list(tmp_path.iterdir()) == [lock]


def test_cli_success_and_controlled_quality_report_do_not_log_rows(monkeypatch, capsys, tmp_path):
    monkeypatch.setattr("sys.argv", ["export_training_dataset", "--output", str(tmp_path / "out")])
    report = {"included_samples": 0, "representative_data_confirmed": False}
    monkeypatch.setattr(command, "run", AsyncMock(return_value=report))
    assert command.main() == 0
    assert json.loads(capsys.readouterr().out) == report
    monkeypatch.setattr(command, "run", AsyncMock(side_effect=CandidateQualityError(report)))
    assert command.main() == 2
    assert json.loads(capsys.readouterr().out) == report


async def test_cli_rejects_repository_destination_before_connecting(monkeypatch):
    from pathlib import Path

    monkeypatch.setenv("DATASET_HMAC_SECRET", SECRET.get_secret_value())
    engine = Mock()
    monkeypatch.setattr(command, "create_async_engine", engine)
    args = SimpleNamespace(output=Path(command.__file__).resolve().parents[1] / "output")
    with pytest.raises(CandidateDataError, match="outside"):
        await command.run(args)
    engine.assert_not_called()


async def test_command_sets_consistent_readonly_transaction_and_disables_sql_logging(
    monkeypatch, tmp_path
):
    monkeypatch.setenv("DATASET_HMAC_SECRET", SECRET.get_secret_value())
    engine = AsyncMock()
    create = Mock(return_value=engine)
    monkeypatch.setattr(command, "create_async_engine", create)
    db = AsyncMock(spec=AsyncSession)
    db.begin.return_value = db
    db.__aenter__.return_value = db
    db.scalar.return_value = AS_OF
    factory = Mock(return_value=db)
    factory_builder = Mock(return_value=factory)
    monkeypatch.setattr(command, "async_sessionmaker", factory_builder)
    extraction = Mock(return_value=stream(rows()))
    monkeypatch.setattr(command, "iter_candidate_rows", extraction)
    args = SimpleNamespace(
        output=tmp_path / "out", overwrite=False, allow_incomplete=False, batch_size=2
    )
    report = await command.run(args)
    assert report["included_samples"] == 12
    assert str(db.execute.call_args.args[0]) == (
        "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY"
    )
    assert create.call_args.kwargs == {"echo": False, "hide_parameters": True}
    assert factory_builder.call_args.kwargs["autoflush"] is False
    assert extraction.call_args.kwargs == {"as_of": AS_OF, "batch_size": 2}
    engine.dispose.assert_awaited_once()
