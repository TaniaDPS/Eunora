"""Protected writes and their replays use the current session in PostgreSQL."""

import asyncio
from contextvars import ContextVar
from datetime import timedelta
from unittest.mock import AsyncMock
from uuid import uuid4

import pytest
from sqlalchemy import func, select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.routes import usage
from app.core.config import settings
from app.core.security import generate_session_token, hash_session_token
from app.models import (
    AcceptanceShadow,
    AnonymousSession,
    Intervention,
    InterventionFeedback,
    InterventionPreference,
    InterventionResponseEvent,
    UsageMetric,
)
from tests.integration.test_acceptance_shadow import training_grant
from tests.integration.test_general_usage_rules import general as general
from tests.integration.test_general_usage_rules import rules as rules
from tests.integration.test_old_metrics import anonymous_session, authorization, consent

pytestmark = pytest.mark.integration
SESSIONS = "/api/v1/sessions/me"
INTERVENTIONS = "/api/v1/interventions"


@pytest.fixture
async def prediction(rules, session_factory, monkeypatch):
    monkeypatch.setattr(settings, "ml_shadow_enabled", True)
    if rules.begin.hour == 23:
        async with session_factory() as db, db.begin():
            preferences = await db.get(InterventionPreference, rules.owner_id)
            preferences.time_zone = "Etc/GMT-8"
    await training_grant(session_factory, rules.owner_id, rules.begin - timedelta(minutes=2))
    scheduled = AsyncMock()
    monkeypatch.setattr(usage, "predict_after_response", scheduled)
    return scheduled


async def commit_in_order(session_factory, monkeypatch, first, second):
    """Hold the first transaction at commit until PostgreSQL reports the second blocked."""
    ready = asyncio.Event()
    release = asyncio.Event()
    commit = AsyncSession.commit
    blocking_pid = None
    first_request: ContextVar[bool] = ContextVar("first_request", default=False)

    async def gated_commit(db):
        nonlocal blocking_pid
        if first_request.get():
            connection = await db.connection()
            blocking_pid = await connection.scalar(select(func.pg_backend_pid()))
            ready.set()
            await release.wait()
        await commit(db)

    async def run_first():
        token = first_request.set(True)
        try:
            return await first()
        finally:
            first_request.reset(token)

    tasks = []
    with monkeypatch.context() as patch:
        patch.setattr(AsyncSession, "commit", gated_commit)
        first_task = asyncio.create_task(run_first())
        tasks.append(first_task)
        try:
            await asyncio.wait_for(ready.wait(), 5)
            second_task = asyncio.create_task(second())
            tasks.append(second_task)
            async with session_factory() as observer, asyncio.timeout(5):
                while not await observer.scalar(
                    text(
                        "SELECT EXISTS (SELECT 1 FROM pg_locks "
                        "WHERE NOT granted AND :blocker = ANY(pg_blocking_pids(pid)))"
                    ),
                    {"blocker": blocking_pid},
                ):
                    assert not second_task.done(), "second request completed without waiting"
                    await asyncio.sleep(0.01)
            release.set()
            return await asyncio.wait_for(asyncio.gather(*tasks), 10)
        finally:
            for task in tasks:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)


async def persisted_state(session_factory, owner_id):
    async with session_factory() as db:
        counts = [
            await db.scalar(select(func.count()).select_from(model).filter_by(profile_id=owner_id))
            for model in (UsageMetric, AcceptanceShadow, InterventionResponseEvent)
        ]
        interventions = (
            await db.execute(
                select(
                    Intervention.id,
                    Intervention.status,
                    Intervention.responded_at,
                    Intervention.postponed_until,
                )
                .where(Intervention.profile_id == owner_id)
                .order_by(Intervention.id)
            )
        ).all()
    return tuple(counts), [tuple(row) for row in interventions]


async def send_alert(rules, payload):
    result = await rules.post(payload)
    assert result.status_code == 201, result.text
    return result.json()["intervention"]["id"]


def response_payload():
    return {"client_response_id": str(uuid4()), "action": "accepted"}


def assert_unauthorized(result):
    assert result.status_code == 401, result.text
    assert result.headers["WWW-Authenticate"] == "Bearer"
    assert result.json()["error"]["code"] == "unauthorized"


@pytest.mark.parametrize("endpoint", ["metric", "response"])
@pytest.mark.parametrize("replay", [False, True])
async def test_logout_first_rejects_in_flight_write_or_replay(
    client, rules, prediction, session_factory, monkeypatch, endpoint, replay
):
    payload = rules.payload(observed_duration_seconds=300)
    if endpoint == "response":
        intervention_id = await send_alert(rules, payload)
        path = f"{INTERVENTIONS}/{intervention_id}/responses"
        payload = response_payload()
    else:
        path = "/api/v1/usage-metrics"

    async def write():
        return await client.post(path, headers=rules.headers, json=payload)

    if replay:
        initial = await write()
        assert initial.status_code == (201 if endpoint == "metric" else 200), initial.text
        retry = await write()
        assert retry.status_code == 200, retry.text
        expected = {**initial.json(), "replayed": True} if endpoint == "metric" else initial.json()
        assert retry.json() == expected

    before = await persisted_state(session_factory, rules.owner_id)
    prediction.reset_mock()
    revoked, rejected = await commit_in_order(
        session_factory,
        monkeypatch,
        lambda: client.delete(SESSIONS, headers=rules.headers),
        write,
    )
    assert revoked.status_code == 204
    assert_unauthorized(rejected)
    assert_unauthorized(await write())
    assert await persisted_state(session_factory, rules.owner_id) == before
    prediction.assert_not_called()


async def test_metric_commit_holds_the_session_until_logout_can_finish(
    client, rules, prediction, session_factory, monkeypatch
):
    payload = rules.payload(observed_duration_seconds=300)
    created, revoked = await commit_in_order(
        session_factory,
        monkeypatch,
        lambda: rules.post(payload),
        lambda: client.delete(SESSIONS, headers=rules.headers),
    )
    assert created.status_code == 201, created.text
    assert revoked.status_code == 204
    counts, interventions = await persisted_state(session_factory, rules.owner_id)
    assert counts == (1, 1, 0)
    assert len(interventions) == 1
    prediction.assert_awaited_once()
    assert_unauthorized(await rules.post(payload))


@pytest.mark.parametrize("mutation", ["rotate", "delete", "consent"])
async def test_metric_write_observes_committed_profile_changes(
    client, rules, prediction, session_factory, monkeypatch, mutation
):
    async def change():
        if mutation == "rotate":
            result = await client.post(
                f"{SESSIONS}/rotate",
                headers=rules.headers,
                json={"new_session_token": generate_session_token()},
            )
            assert result.status_code == 200, result.text
        elif mutation == "delete":
            result = await client.delete("/api/v1/profiles/me", headers=rules.headers)
            assert result.status_code == 200, result.text
        else:
            await consent(client, rules.token, action="revoked")

    _, rejected = await commit_in_order(
        session_factory,
        monkeypatch,
        change,
        lambda: rules.post(rules.payload(observed_duration_seconds=300)),
    )
    if mutation == "consent":
        assert rejected.status_code == 403, rejected.text
        assert rejected.json()["error"]["code"] == "usage_metrics_consent_required"
    else:
        assert_unauthorized(rejected)
    assert await persisted_state(session_factory, rules.owner_id) == ((0, 0, 0), [])
    prediction.assert_not_called()


@pytest.mark.parametrize(
    ("failure_at", "change", "expected_status"),
    [("flush", None, 200), ("flush", "logout", 401), ("commit", "consent", 403)],
)
async def test_metric_rollback_recovers_only_with_current_authorization(
    client, rules, prediction, session_factory, monkeypatch, failure_at, change, expected_status
):
    payload = rules.payload(observed_duration_seconds=300)
    flush, commit, rollback = AsyncSession.flush, AsyncSession.commit, AsyncSession.rollback
    failed_session = None
    winner = None

    def fail(db):
        nonlocal failed_session
        failed_session = db
        raise IntegrityError("synthetic integrity failure", None, ValueError("BE-13 test"))

    async def flush_metric(db, objects=None):
        if failed_session is None and any(isinstance(row, UsageMetric) for row in db.new):
            fail(db)
        await flush(db, objects)

    async def commit_metric(db):
        if failed_session is None:
            fail(db)
        await commit(db)

    async def rollback_metric(db):
        nonlocal winner
        await rollback(db)
        if db is not failed_session:
            return
        winner = await rules.post(payload)
        assert winner.status_code == 201, winner.text
        if change == "logout":
            assert (await client.delete(SESSIONS, headers=rules.headers)).status_code == 204
        elif change == "consent":
            await consent(client, rules.token, action="revoked")

    hook = flush_metric if failure_at == "flush" else commit_metric
    monkeypatch.setattr(AsyncSession, failure_at, hook)
    monkeypatch.setattr(AsyncSession, "rollback", rollback_metric)
    recovered = await rules.post(payload)

    assert failed_session is not None and winner is not None
    assert recovered.status_code == expected_status, recovered.text
    if change is None:
        assert recovered.json() == {**winner.json(), "replayed": True}
    elif change == "logout":
        assert_unauthorized(recovered)
    else:
        assert recovered.json()["error"]["code"] == "usage_metrics_consent_required"
    counts, interventions = await persisted_state(session_factory, rules.owner_id)
    assert counts == (1, 0 if change == "consent" else 1, 0)
    assert len(interventions) == 1
    prediction.assert_awaited_once()


async def test_another_session_of_same_profile_can_respond_after_logout(
    client, rules, prediction, session_factory
):
    intervention_id = await send_alert(rules, rules.payload(observed_duration_seconds=300))
    path = f"{INTERVENTIONS}/{intervention_id}/responses"
    other_token = generate_session_token()
    async with session_factory() as db, db.begin():
        db.add(
            AnonymousSession(profile_id=rules.owner_id, token_hash=hash_session_token(other_token))
        )
    assert (await client.delete(SESSIONS, headers=rules.headers)).status_code == 204
    payload = response_payload()
    assert_unauthorized(await client.post(path, headers=rules.headers, json=payload))
    assert_unauthorized(await client.post(path, headers=authorization("invalid"), json=payload))
    _, unrelated_token = await anonymous_session(client)
    unrelated = await client.post(path, headers=authorization(unrelated_token), json=payload)
    assert unrelated.status_code == 404
    accepted = await client.post(path, headers=authorization(other_token), json=payload)
    assert accepted.status_code == 200, accepted.text
    assert accepted.json()["status"] == "accepted"


async def test_feedback_and_response_use_compatible_lock_order(
    client, rules, prediction, session_factory, monkeypatch
):
    intervention_id = await send_alert(rules, rules.payload(observed_duration_seconds=300))
    path = f"{INTERVENTIONS}/{intervention_id}"
    feedback, response = await commit_in_order(
        session_factory,
        monkeypatch,
        lambda: client.put(
            f"{path}/feedback",
            headers=rules.headers,
            json={"rating": "useful", "false_positive": False},
        ),
        lambda: client.post(f"{path}/responses", headers=rules.headers, json=response_payload()),
    )
    assert feedback.status_code == response.status_code == 200, (feedback.text, response.text)
    assert response.json()["status"] == "accepted"
    async with session_factory() as db:
        feedback_count = await db.scalar(
            select(func.count(InterventionFeedback.id)).filter_by(profile_id=rules.owner_id)
        )
        assert feedback_count == 1
