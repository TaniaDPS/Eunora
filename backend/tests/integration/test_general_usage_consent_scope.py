"""P1 consent-scope transitions through the API on disposable PostgreSQL 16."""

from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import UUID

import pytest
from sqlalchemy import func, select

from app.core.config import settings
from app.models import UsageMetric
from app.services import consents
from tests.integration.test_anonymous_flow import authorization, create_session, set_consent
from tests.integration.test_general_usage import contend
from tests.test_general_usage import PATH
from tests.test_general_usage import payload as base_payload
from tests.test_general_usage_consent_scope import CONSENTS, expanded_grant

pytestmark = pytest.mark.integration


@pytest.fixture
async def scope(client, monkeypatch):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", False)
    monkeypatch.setattr(settings, "usage_metrics_notice_version", "consent-v1")
    monkeypatch.setattr(settings, "usage_metrics_general_notice_version", "usage-general-v1")
    owner_id, token = await create_session(client)
    begin = datetime.now(UTC) - timedelta(minutes=30)
    clock = Mock()
    clock.now.return_value = begin - timedelta(minutes=5)
    monkeypatch.setattr(consents, "datetime", clock)
    assert (
        await set_consent(client, token, "usage_metrics_processing", "granted")
    ).status_code == 201

    async def post(context="general_usage_v1", **changes):
        return await client.post(
            PATH,
            headers=authorization(token),
            json=base_payload(
                capture_context=context,
                window_start=begin.isoformat(),
                window_end=(begin + timedelta(minutes=5)).isoformat(),
                **changes,
            ),
        )

    async def grant(**changes):
        return await client.post(
            CONSENTS, headers=authorization(token), json=expanded_grant(**changes)
        )

    return SimpleNamespace(
        owner_id=UUID(owner_id), token=token, begin=begin, clock=clock, post=post, grant=grant
    )


@pytest.mark.parametrize("context", ["general_usage_v1", "unknown_v1"])
async def test_old_scope_and_disabled_gate_cannot_store_general_capture(
    scope, session_factory, monkeypatch, context
):
    assert (await scope.post(context)).json()["error"]["code"] == "general_usage_capture_disabled"
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    denied = await scope.post(context)
    assert denied.status_code == 403
    assert denied.json()["error"]["code"] == "general_usage_consent_required"
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(UsageMetric)
                .where(UsageMetric.profile_id == scope.owner_id)
            )
            == 0
        )
    assert (await scope.grant(presented_notice_version=None)).status_code == 409
    accepted = await scope.grant()
    assert accepted.status_code == 201
    assert (await scope.post(context)).status_code == 201
    monkeypatch.setattr(settings, "general_usage_capture_enabled", False)
    assert (await scope.post(context)).status_code == 403


async def test_legacy_revocation_and_new_grant_do_not_reauthorize_old_windows(
    scope, client, monkeypatch
):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    assert (await scope.grant()).status_code == 201
    assert (await scope.post()).status_code == 201
    scope.clock.now.return_value = scope.begin + timedelta(minutes=6)
    assert (
        await set_consent(client, scope.token, "usage_metrics_processing", "revoked")
    ).status_code == 201
    assert (await scope.post()).status_code == 403
    scope.clock.now.return_value = scope.begin + timedelta(minutes=7)
    assert (await scope.grant()).status_code == 201
    assert (await scope.post()).status_code == 403
    # A copied server version still cannot grant the expanded scope.
    assert (await scope.grant(presented_notice_version=None)).status_code == 409


@pytest.mark.parametrize("context", ["general_usage_v1", "unknown_v1"])
async def test_upgrade_racing_with_pre_upgrade_window_is_never_retroactive(
    scope, session_factory, integration_engine, monkeypatch, context
):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    scope.clock.now.return_value = scope.begin + timedelta(minutes=6)
    results = await contend(
        scope,
        session_factory,
        integration_engine,
        [
            lambda: scope.post(context),
            lambda: scope.grant(),
        ],
    )
    # Whether the grant orders first or second, it did not exist at capture time.
    assert [r.status_code for r in results] == [403, 201]
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(UsageMetric)
                .where(UsageMetric.profile_id == scope.owner_id)
            )
            == 0
        )
