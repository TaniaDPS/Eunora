"""Delivery snapshot races on guarded, disposable PostgreSQL 16."""

import asyncio
from uuid import uuid4

import pytest
from sqlalchemy import event, select

from app.models import AnonymousProfile
from tests.integration.test_general_usage import contend
from tests.integration.test_general_usage import general as general
from tests.integration.test_general_usage_rules import count_alerts
from tests.integration.test_general_usage_rules import rules as rules

pytestmark = pytest.mark.integration
PATH = "/api/v1/interventions"


async def generate(rules):
    body = rules.payload(observed_duration_seconds=300)
    result = await rules.post(body)
    assert result.status_code == 201, result.text
    return body, result.json()["intervention"]


async def test_immediate_replay_and_parallel_recovery_share_one_occurrence(
    client, rules, session_factory, integration_engine
):
    body, alert = await generate(rules)
    detail = f"{PATH}/{alert['id']}?deliverable_only=true"
    results = await contend(
        rules,
        session_factory,
        integration_engine,
        [
            lambda: rules.post(body),
            lambda: client.get(detail, headers=rules.headers),
            lambda: client.get(f"{PATH}?deliverable_only=true", headers=rules.headers),
        ],
    )
    assert [r.status_code for r in results] == [200, 200, 200]
    assert results[0].json()["replayed"]
    assert results[0].json()["intervention"]["delivery"] is None
    assert results[1].json()["id"] == results[2].json()[0]["id"] == alert["id"]
    assert results[1].json()["delivery"] == results[2].json()[0]["delivery"]
    assert await count_alerts(session_factory, rules.owner_id) == 1


@pytest.mark.parametrize("mutation", ["response", "preference", "revoke", "config", "intention"])
async def test_snapshot_serializes_with_restrictions_and_voluntary_response(
    client, rules, session_factory, integration_engine, mutation
):
    _, alert = await generate(rules)
    detail = f"{PATH}/{alert['id']}?deliverable_only=true"

    async def restrict():
        if mutation == "response":
            return await client.post(
                f"{PATH}/{alert['id']}/responses",
                headers=rules.headers,
                json={"client_response_id": str(uuid4()), "action": "dismissed"},
            )
        if mutation == "revoke":
            return await client.post(
                "/api/v1/privacy/consent-events",
                headers=rules.headers,
                json={
                    "client_event_id": str(uuid4()),
                    "consent_type": "usage_metrics_processing",
                    "action": "revoked",
                    "notice_version": "usage-general-v1",
                },
            )
        if mutation == "intention":
            return await client.post(
                "/api/v1/guiding-intentions",
                headers=rules.headers,
                json={
                    "client_guiding_intention_id": str(uuid4()),
                    "area": "rest",
                    "statement_kind": "custom_local",
                    "suggestion_frequency": "balanced",
                },
            )
        return await client.patch(
            "/api/v1/profiles/me/intervention-preferences",
            headers=rules.headers,
            json={"suggestions_enabled": False}
            if mutation == "preference"
            else {"recreational_daily_limit_seconds": 301},
        )

    results = await contend(
        rules,
        session_factory,
        integration_engine,
        [lambda: client.get(detail, headers=rules.headers), restrict],
    )
    assert results[0].status_code in (200, 404)
    assert results[1].status_code in (200, 201), results[1].text
    assert (await client.get(detail, headers=rules.headers)).status_code == 404
    history = await client.get(f"{PATH}/{alert['id']}", headers=rules.headers)
    assert history.status_code == 200 and history.json()["delivery"] is None
    assert await count_alerts(session_factory, rules.owner_id) == 1


@pytest.mark.parametrize("change", ["logout", "expire"])
async def test_waiting_snapshot_rechecks_session_and_time_after_lock(
    client, rules, session_factory, integration_engine, change
):
    _, alert = await generate(rules)
    waiting = asyncio.Event()

    def observe(_conn, _cursor, sql, _params, _context, _many):
        if "FOR UPDATE" in sql and "anonymous_profiles.id" in sql:
            waiting.set()

    async with session_factory() as locker:
        await locker.scalar(
            select(AnonymousProfile.id)
            .where(AnonymousProfile.id == rules.owner_id)
            .with_for_update()
        )
        event.listen(integration_engine.sync_engine, "before_cursor_execute", observe)
        task = asyncio.create_task(
            client.get(f"{PATH}/{alert['id']}?deliverable_only=true", headers=rules.headers)
        )
        try:
            await asyncio.wait_for(waiting.wait(), 5)
            assert not task.done()
            if change == "logout":
                result = await client.delete("/api/v1/sessions/me", headers=rules.headers)
                assert result.status_code == 204
            else:
                from datetime import timedelta

                rules.clock.now.return_value += timedelta(seconds=900)
            await locker.commit()
            result = await asyncio.wait_for(task, 10)
            assert result.status_code == (401 if change == "logout" else 404), result.text
        finally:
            event.remove(integration_engine.sync_engine, "before_cursor_execute", observe)
            if not task.done():
                task.cancel()
            await asyncio.gather(task, return_exceptions=True)
