import asyncio
from datetime import timedelta

import pytest
from sqlalchemy import func, select

from app.main import app
from app.models import Intervention, UsageMetric
from app.services import consents, metrics
from tests.integration.test_focus_contract import clock as clock
from tests.integration.test_old_metrics import (
    anonymous_session,
    authorization,
    consent,
    metric_payload,
)
from tests.test_focus_contract import focus_payload
from tests.test_general_usage_consent_scope import CONSENTS, expanded_grant

pytestmark = pytest.mark.integration
METRICS = "/api/v1/usage-metrics"


@pytest.fixture
async def session(client, clock, monkeypatch):
    monkeypatch.setattr(metrics, "datetime", clock)
    monkeypatch.setattr(consents, "datetime", clock)
    profile_id, token = await anonymous_session(client)
    await consent(client, token)
    headers = authorization(token)
    created = await client.post("/api/v1/focus-sessions", headers=headers, json=focus_payload())
    assert created.status_code == 201, created.text
    focus_id = created.json()["id"]
    base = clock.now.return_value

    def payload(begin, end, category, seconds):
        return metric_payload(
            base + timedelta(minutes=end),
            focus_session_id=focus_id,
            window_start=(base + timedelta(minutes=begin)).isoformat(),
            observed_category=category,
            observed_duration_seconds=seconds,
            opening_count=0,
            coverage_complete=True,
        )

    async def post(body):
        return await client.post(METRICS, headers=headers, json=body)

    return profile_id, token, base, payload, post


async def test_competing_categories_consume_once_even_after_api_restart(
    session, clock, session_factory
):
    profile_id, _, base, payload, post = session
    clock.now.return_value = base + timedelta(minutes=10)
    first = await post(payload(0, 5, "social", 290))
    assert first.status_code == 201 and first.json()["intervention"] is None
    competing = [payload(5, 10, "video", 10), payload(5, 10, "communication", 10)]
    responses = await asyncio.gather(*(post(metric) for metric in competing))
    assert [response.status_code for response in responses] == [201, 201]
    winners = [index for index, response in enumerate(responses) if response.json()["intervention"]]
    assert len(winners) == 1
    winner = winners[0]
    replay = await post(competing[winner])
    assert replay.status_code == 200
    assert replay.json()["intervention"] == responses[winner].json()["intervention"]
    conflict = await post({**competing[winner], "opening_count": 1})
    assert conflict.status_code == 409

    # Restart the API lifespan (including its cached strategy) against the same database.
    async with app.router.lifespan_context(app):
        clock.now.return_value = base + timedelta(minutes=15)
        for body, expected in [
            (payload(5, 10, "entertainment", 280), 201),
            (payload(9, 15, "social", 300), 409),
            (payload(10, 15, "video", 299), 201),
        ]:
            result = await post(body)
            assert result.status_code == expected, result.text
            if expected == 201:
                assert result.json()["intervention"] is None
        second = await post(payload(10, 15, "communication", 1))
        assert second.status_code == 201 and second.json()["intervention"] is not None

    async with session_factory() as db:
        windows = list(
            await db.scalars(
                select(UsageMetric.window_end)
                .join(Intervention, Intervention.usage_metric_id == UsageMetric.id)
                .where(Intervention.profile_id == profile_id)
                .order_by(UsageMetric.window_end)
            )
        )
        assert windows == [base + timedelta(minutes=10), base + timedelta(minutes=15)]
        assert (
            await db.scalar(select(func.count()).where(UsageMetric.profile_id == profile_id)) == 6
        )


async def test_focus_partitions_are_isolated_by_owner(session, clock, client):
    _, _, base, payload, post = session
    _, other_token = await anonymous_session(client)
    await consent(client, other_token)
    other_headers = authorization(other_token)
    created = await client.post(
        "/api/v1/focus-sessions", headers=other_headers, json=focus_payload()
    )
    assert created.status_code == 201, created.text

    clock.now.return_value = base + timedelta(minutes=5)
    body = payload(0, 5, "social", 300)
    assert (await post(body)).status_code == 201
    assert (await client.post(METRICS, headers=other_headers, json=body)).status_code == 404
    other = {**body, "focus_session_id": created.json()["id"]}
    result = await client.post(METRICS, headers=other_headers, json=other)
    assert result.status_code == 201, result.text
    assert result.json()["metric"]["client_metric_id"] == body["client_metric_id"]


@pytest.mark.parametrize("expanded_scope", [False, True])
async def test_postgres_revocation_disqualifies_earlier_capture(
    session, clock, client, expanded_scope
):
    _, token, base, payload, post = session
    clock.now.return_value = base + timedelta(minutes=5)
    before = await post(payload(0, 5, "social", 299))
    assert before.status_code == 201 and before.json()["intervention"] is None
    await consent(client, token, action="revoked")
    denied = await post(payload(5, 10, "video", 300))
    assert denied.status_code == 403
    clock.now.return_value = base + timedelta(minutes=10)
    if expanded_scope:
        grant = await client.post(CONSENTS, headers=authorization(token), json=expanded_grant())
        assert grant.status_code == 201, grant.text
    else:
        await consent(client, token)
    clock.now.return_value = base + timedelta(minutes=15)
    for body in [payload(5, 10, "video", 299), payload(10, 15, "social", 299)]:
        result = await post(body)
        assert result.status_code == 201 and result.json()["intervention"] is None
    last = await post(payload(10, 15, "communication", 1))
    assert last.status_code == 201 and last.json()["intervention"] is not None
