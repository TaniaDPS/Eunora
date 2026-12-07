"""P1: expanded processing is opt-in, versioned, and independent of focus."""

from datetime import timedelta
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.api.routes import focus as focus_routes
from app.core.config import Settings, settings
from app.domain.enums import ConsentType
from app.services import consents, focus, metrics
from app.services.consents import resolve_consent_state
from tests.test_focus_contract import focus_payload
from tests.test_general_usage import BASE, PATH, payload
from tests.test_owner_isolation import owners_client as owners_client

CONSENTS = "/api/v1/privacy/consent-events"


@pytest.fixture
def h(owners_client, monkeypatch):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", False)
    monkeypatch.setattr(settings, "usage_metrics_notice_version", "consent-v1")
    monkeypatch.setattr(settings, "usage_metrics_general_notice_version", "usage-general-v1")
    clock = Mock()
    clock.now.return_value = BASE - timedelta(minutes=5)
    for module in (consents, focus_routes, focus, metrics):
        monkeypatch.setattr(module, "datetime", clock)
    return SimpleNamespace(**vars(owners_client), owner=owners_client.owners[0], clock=clock)


def expanded_grant(**changes):
    return {
        "client_event_id": str(uuid4()),
        "consent_type": "usage_metrics_processing",
        "action": "granted",
        "notice_version": settings.usage_metrics_general_notice_version,
        "presented_notice_version": settings.usage_metrics_general_notice_version,
        **changes,
    }


async def grant(h, **changes):
    return await h.client.post(CONSENTS, headers=h.owner.headers, json=expanded_grant(**changes))


async def post(h, context="general_usage_v1", **changes):
    return await h.client.post(
        PATH, headers=h.owner.headers, json=payload(capture_context=context, **changes)
    )


def test_default_configuration_keeps_general_reception_disabled(monkeypatch):
    for key in (
        "GENERAL_USAGE_CAPTURE_ENABLED",
        "USAGE_METRICS_NOTICE_VERSION",
        "USAGE_METRICS_GENERAL_NOTICE_VERSION",
    ):
        monkeypatch.delenv(key, raising=False)
    configured = Settings(_env_file=None)
    assert configured.general_usage_capture_enabled is False
    assert configured.usage_metrics_notice_version == "consent-v1"
    assert configured.usage_metrics_general_notice_version == "usage-general-v1"


@pytest.mark.parametrize("expanded", ["", "x" * 31, "consent-v1"])
def test_expanded_notice_must_be_distinct_and_valid(expanded):
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            usage_metrics_notice_version="consent-v1",
            usage_metrics_general_notice_version=expanded,
        )


@pytest.mark.parametrize("context", ["general_usage_v1", "unknown_v1"])
@pytest.mark.parametrize("expanded", [False, True])
async def test_disabled_gate_rejects_even_explicit_grants(h, context, expanded):
    if expanded:
        assert (await grant(h)).status_code == 201
    result = await post(h, context)
    assert result.status_code == 403
    assert result.json()["error"]["code"] == "general_usage_capture_disabled"


@pytest.mark.parametrize("context", ["general_usage_v1", "unknown_v1"])
async def test_historical_authorization_cannot_enable_expanded_capture(h, monkeypatch, context):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    result = await post(h, context)
    assert result.status_code == 403
    assert result.json()["error"]["code"] == "general_usage_consent_required"
    states = (await h.client.get("/api/v1/privacy/consents", headers=h.owner.headers)).json()
    state = next(s for s in states if s["consent_type"] == "usage_metrics_processing")
    assert state["is_active"] is state["is_current"] is True
    assert state["required_notice_version"] == "consent-v1"
    # The current old client copies this version. It can renew focus only.
    assert (
        await grant(
            h, notice_version=state["required_notice_version"], presented_notice_version=None
        )
    ).status_code == 201
    assert (await post(h, context)).status_code == 403


@pytest.mark.parametrize("context", ["general_usage_v1", "unknown_v1"])
async def test_renewing_historical_scope_does_not_reuse_an_older_expanded_grant(
    h, monkeypatch, context
):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    assert (await grant(h)).status_code == 201
    h.clock.now.return_value = BASE - timedelta(minutes=4)
    assert (
        await grant(h, notice_version="consent-v1", presented_notice_version=None)
    ).status_code == 201
    denied = await post(h, context)
    assert denied.status_code == 403
    assert denied.json()["error"]["code"] == "general_usage_consent_required"


async def test_disabling_reception_blocks_identical_replay_without_revoking_consent(h, monkeypatch):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    assert (await grant(h)).status_code == 201
    body = payload()
    assert (await h.client.post(PATH, headers=h.owner.headers, json=body)).status_code == 201
    monkeypatch.setattr(settings, "general_usage_capture_enabled", False)
    replay = await h.client.post(PATH, headers=h.owner.headers, json=body)
    assert replay.status_code == 403
    assert replay.json()["error"]["code"] == "general_usage_capture_disabled"
    assert await consents.consent_is_active(
        h.db, h.owner.profile_id, ConsentType.USAGE_METRICS_PROCESSING
    )


@pytest.mark.parametrize("context", ["general_usage_v1", "unknown_v1"])
async def test_new_presented_authorization_and_gate_allow_only_subsequent_capture(
    h, monkeypatch, context
):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    # The old focus grant predates capture, but a later expanded grant cannot
    # authorize that same capture retroactively.
    h.clock.now.return_value = BASE + timedelta(minutes=6)
    assert (await grant(h)).status_code == 201
    assert (await post(h, context)).status_code == 403
    accepted = await post(
        h,
        context,
        window_start=(BASE + timedelta(minutes=7)).isoformat(),
        window_end=(BASE + timedelta(minutes=8)).isoformat(),
        observed_duration_seconds=30,
    )
    assert accepted.status_code == 201, accepted.text
    assert accepted.json()["intervention"] is None


@pytest.mark.parametrize("presented", [None, "consent-v1", "usage-general-v0"])
@pytest.mark.parametrize("idempotent", [False, True])
async def test_old_clients_cannot_grant_expanded_notice_by_copying_required_version(
    h, presented, idempotent
):
    assert (await grant(h)).status_code == 201
    states = (await h.client.get("/api/v1/privacy/consents", headers=h.owner.headers)).json()
    state = next(s for s in states if s["consent_type"] == "usage_metrics_processing")
    assert state["required_notice_version"] == "usage-general-v1"
    assert state["is_active"] is state["is_current"] is True
    h.db.reset_mock()
    result = await grant(
        h,
        notice_version=state["required_notice_version"],
        presented_notice_version=presented,
        client_event_id=str(uuid4()) if idempotent else None,
    )
    assert result.status_code == 409
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()


async def test_replaying_expanded_grant_requires_presentation_and_cannot_restore_revoked_scope(
    h, monkeypatch
):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    body = expanded_grant()
    first = await h.client.post(CONSENTS, headers=h.owner.headers, json=body)
    assert first.status_code == 201
    assert (await post(h)).status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=6)
    revoked = await grant(
        h, action="revoked", notice_version="consent-v1", presented_notice_version=None
    )
    assert revoked.status_code == 201
    without_presentation = {**body, "presented_notice_version": None}
    assert (
        await h.client.post(CONSENTS, headers=h.owner.headers, json=without_presentation)
    ).status_code == 409
    replay = await h.client.post(CONSENTS, headers=h.owner.headers, json=body)
    assert replay.status_code == 201
    assert replay.json()["id"] == first.json()["id"]
    assert (await post(h)).status_code == 403


@pytest.mark.parametrize("version", ["consent-v1", "previous-notice"])
async def test_legacy_revocation_disables_both_scopes_without_new_presentation(
    h, monkeypatch, version
):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    assert (await grant(h)).status_code == 201
    assert (await post(h)).status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=6)
    assert (
        await grant(h, action="revoked", notice_version=version, presented_notice_version=None)
    ).status_code == 201
    assert (await post(h)).status_code == 403
    assert (await post(h, None)).status_code == 403
    h.clock.now.return_value = BASE + timedelta(minutes=7)
    assert (await grant(h)).status_code == 201
    assert (await post(h)).status_code == 403  # Old epoch, even with renewed expanded scope.


@pytest.mark.parametrize("expanded", [False, True])
@pytest.mark.parametrize("versioned", [False, True])
async def test_focus_remains_authorized_with_either_scope_and_gate_disabled(h, expanded, versioned):
    if expanded:
        assert (await grant(h)).status_code == 201
    h.clock.now.return_value = BASE
    session = await h.client.post(
        "/api/v1/focus-sessions", headers=h.owner.headers, json=focus_payload()
    )
    assert session.status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=5)
    result = await post(
        h, "focus_work_v1" if versioned else None, focus_session_id=session.json()["id"]
    )
    assert result.status_code == 201, result.text


async def test_focus_capture_can_cross_scope_upgrade_without_losing_its_context(h):
    h.clock.now.return_value = BASE
    session = await h.client.post(
        "/api/v1/focus-sessions", headers=h.owner.headers, json=focus_payload()
    )
    h.clock.now.return_value = BASE + timedelta(minutes=2)
    assert (await grant(h)).status_code == 201
    result = await post(h, "focus_work_v1", focus_session_id=session.json()["id"])
    assert result.status_code == 201, result.text


async def test_expanded_processing_does_not_implicitly_change_be6_notice_policy(h):
    response = await grant(h)
    assert response.status_code == 201
    latest = await consents.latest_consent_event(
        h.db, h.owner.profile_id, ConsentType.USAGE_METRICS_PROCESSING
    )
    assert resolve_consent_state(latest, ConsentType.USAGE_METRICS_PROCESSING).is_active
    assert not resolve_consent_state(
        latest,
        ConsentType.USAGE_METRICS_PROCESSING,
        required_version=settings.usage_metrics_notice_version,
    ).is_active
