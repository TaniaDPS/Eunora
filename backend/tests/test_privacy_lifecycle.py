import hashlib
import json
from datetime import UTC, datetime, timedelta
from unittest.mock import AsyncMock

import pytest
from sqlalchemy import select

from app.core.security import generate_session_token, hash_session_token
from app.models import AnonymousProfile, DeletionReceipt
from app.services.bundle_retention import purge_candidate_bundles, purge_managed_backups
from app.services.privacy import subject_digest
from app.services.profile_export import COLLECTIONS
from tests.test_old_metrics import NOW, metric_payload
from tests.test_old_metrics import metric_client as metric_client
from tests.test_owner_isolation import owners_client as owners_client


def test_export_allowlists_are_real_columns_and_never_include_credentials():
    for _, model, fields in COLLECTIONS:
        assert set(fields.split()) <= set(model.__table__.columns.keys())
        assert not {
            "token_hash",
            "creation_fingerprint",
            "payload_fingerprint",
            "recovery_key_hash",
            "subject_digest",
        }.intersection(fields.split())


async def test_withdrawal_abstains_from_random_forest_until_private_review(
    metric_client, monkeypatch
):
    from app.core.config import settings

    h = metric_client
    monkeypatch.setattr(settings, "detection_backend", "random_forest")
    h.strategy.name = "random_forest"
    h.strategy.version = "synthetic-test"
    h.db.scalar.side_effect = [
        h.profile.id,
        h.session.id,
        h.consent,
        None,
        h.intention,
        None,
        None,
        "private-digest",
    ]
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )
    assert response.status_code == 201, response.text
    assert response.json()["metric"]["detection_reason"] == "privacy_review_required"
    assert response.json()["intervention"] is None
    h.strategy.evaluate.assert_not_called()


async def test_export_contains_only_own_graph_and_no_operation_secrets(owners_client):
    h = owners_client
    own, other = h.owners
    h.db.bind = h.store.bind
    assert (await h.client.get("/api/v1/profiles/me/export")).status_code == 401
    result = await h.client.get("/api/v1/profiles/me/export", headers=own.headers)
    assert result.status_code == 200, result.text
    body = result.json()
    assert body["version"] == "eunora-profile-export-v1"
    assert body["profile_id"] == str(own.profile_id)
    assert str(other.profile_id) not in result.text
    assert hash_session_token(own.token) not in result.text
    for field in ("token_hash", "recovery_key_hash", "creation_fingerprint", "payload_fingerprint"):
        assert field not in result.text
    assert result.headers["cache-control"] == "no-store"
    assert len(body["data"]["usage_metrics"]) == 1


async def test_lost_delete_response_recovers_by_independent_secret_without_identity(owners_client):
    h = owners_client
    own, other = h.owners
    key = generate_session_token()
    deleted = await h.client.delete(
        "/api/v1/profiles/me", headers={**own.headers, "X-Deletion-Key": key}
    )
    assert deleted.status_code == 200
    assert (await h.client.get("/api/v1/sessions/me", headers=own.headers)).status_code == 401
    result = await h.client.get("/api/v1/privacy/deletion-receipt", headers={"X-Deletion-Key": key})
    assert result.status_code == 200
    assert result.json()["receipt_id"] == deleted.json()["receipt_id"]
    assert not {"profile_id", "token", "recovery_key"}.intersection(result.json())
    assert str(own.profile_id) not in result.text and key not in result.text
    assert (await h.client.get("/api/v1/privacy/deletion-receipt")).status_code == 401
    assert (
        await h.client.get(
            "/api/v1/privacy/deletion-receipt", headers={"X-Deletion-Key": generate_session_token()}
        )
    ).status_code == 404
    assert (await h.client.get("/api/v1/sessions/me", headers=other.headers)).status_code == 200
    receipt = h.store.scalar(select(DeletionReceipt))
    assert receipt.recovery_key_hash == hash_session_token(key)
    assert receipt.subject_digest == subject_digest(own.profile_id)


async def test_deletion_receipt_and_restriction_rollback_together(owners_client):
    h = owners_client
    own = h.owners[0]
    h.db.commit = AsyncMock(side_effect=RuntimeError("commit failed"))
    with pytest.raises(RuntimeError):
        await h.client.delete(
            "/api/v1/profiles/me",
            headers={**own.headers, "X-Deletion-Key": generate_session_token()},
        )
    h.store.rollback()
    assert h.store.get(AnonymousProfile, own.profile_id) is not None
    assert h.store.scalar(select(DeletionReceipt)) is None


def test_bundle_retention_retires_affected_and_expired_only_in_marked_root(tmp_path):
    now = datetime.now(UTC)
    root = tmp_path / "private"
    root.mkdir()
    (root / ".eunora-private-bundles").touch()
    for name, days, subjects in [
        ("affected", 1, {"a": "group"}),
        ("expired", 31, {"b": "group"}),
        ("current", 1, {"b": "group"}),
    ]:
        folder = root / name
        folder.mkdir()
        (folder / "manifest.json").write_text(
            json.dumps({"generated_at": (now - timedelta(days=days)).isoformat()})
        )
        (folder / "dataset.jsonl").write_text("{}\n")
        (folder / "provenance.private.json").write_text(
            json.dumps({"version": 1, "subjects": subjects})
        )
    outside = tmp_path / "keep.txt"
    outside.write_text("keep")
    assert purge_candidate_bundles(root, {"a"}, now=now) == 2
    assert (root / "current").is_dir() and outside.read_text() == "keep"
    with pytest.raises(ValueError):
        purge_candidate_bundles(tmp_path, {"a"}, now=now)


def test_backup_retention_only_deletes_expired_enrolled_unchanged_dumps(tmp_path):
    now = datetime.now(UTC)
    (tmp_path / ".eunora-private-backups").touch()
    for name, age in [("old.dump", 31), ("new.dump", 1)]:
        content = b"synthetic private backup"
        (tmp_path / name).write_bytes(content)
        (tmp_path / f"{name}.backup.json").write_text(
            json.dumps(
                {
                    "file": name,
                    "generated_at": (now - timedelta(days=age)).isoformat(),
                    "sha256": hashlib.sha256(content).hexdigest(),
                }
            )
        )
    (tmp_path / "unenrolled.dump").write_text("keep")
    assert purge_managed_backups(tmp_path, now=now) == 1
    assert not (tmp_path / "old.dump").exists()
    assert (tmp_path / "new.dump").exists() and (tmp_path / "unenrolled.dump").exists()
    (tmp_path / "bad.backup.json").write_text(json.dumps({"file": "../outside.dump"}))
    with pytest.raises(ValueError, match="escaped"):
        purge_managed_backups(tmp_path, now=now)
