"""BE-8 against the guarded PostgreSQL 16 tmpfs instance, including races."""

import asyncio
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import event, func, select, text

from app.api.routes import focus as focus_routes
from app.core.config import settings
from app.domain.enums import ConsentAction, ConsentType
from app.models import AnonymousProfile, ConsentEvent, GuidingIntention, UsageMetric
from app.services import focus
from tests.integration.test_anonymous_flow import authorization, create_session, set_consent
from tests.test_focus_contract import focus_payload
from tests.test_general_usage import PATH
from tests.test_general_usage import payload as base_payload

pytestmark = pytest.mark.integration


@pytest.fixture
async def general(client, session_factory, integration_engine, monkeypatch):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    owner_id, token = await create_session(client)
    begin = datetime.now(UTC) - timedelta(minutes=30)
    async with session_factory() as db:
        assert 160000 <= int(await db.scalar(text("SHOW server_version_num"))) < 170000
        db.add(
            ConsentEvent(
                profile_id=UUID(owner_id),
                consent_type=ConsentType.USAGE_METRICS_PROCESSING,
                action=ConsentAction.GRANTED,
                notice_version=settings.usage_metrics_general_notice_version,
                occurred_at=begin - timedelta(minutes=1),
            )
        )
        guiding = GuidingIntention(
            profile_id=UUID(owner_id),
            client_guiding_intention_id=uuid4(),
            area="rest",
            statement_kind="preset",
            statement_key="rest.protect_sleep.v1",
            suggestion_frequency="balanced",
            started_at=begin - timedelta(minutes=1),
        )
        db.add(guiding)
        await db.commit()
        gid = guiding.id

    def payload(**changes):
        return base_payload(
            window_start=begin.isoformat(),
            window_end=(begin + timedelta(minutes=5)).isoformat(),
            **changes,
        )

    async def post(body):
        return await client.post(PATH, headers=authorization(token), json=body)

    return SimpleNamespace(
        owner_id=UUID(owner_id),
        token=token,
        headers=authorization(token),
        begin=begin,
        guiding_id=gid,
        payload=payload,
        post=post,
    )


async def contend(general, session_factory, engine, operations):
    """Prove both transactions attempted the owner lock before releasing it."""
    reached = asyncio.Event()
    attempts = 0

    def before_execute(_conn, _cursor, statement, _params, _context, _many):
        nonlocal attempts
        if "FOR UPDATE" in statement and "anonymous_profiles.id" in statement:
            attempts += 1
            if attempts == len(operations):
                reached.set()

    tasks = []
    async with session_factory() as locker:
        await locker.scalar(
            select(AnonymousProfile.id)
            .where(AnonymousProfile.id == general.owner_id)
            .with_for_update()
        )
        event.listen(engine.sync_engine, "before_cursor_execute", before_execute)
        try:
            tasks = [asyncio.create_task(operation()) for operation in operations]
            await asyncio.wait_for(reached.wait(), 5)
            assert not any(task.done() for task in tasks)
            await locker.commit()
            return await asyncio.wait_for(asyncio.gather(*tasks), 10)
        finally:
            event.remove(engine.sync_engine, "before_cursor_execute", before_execute)
            for task in tasks:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)


@pytest.mark.parametrize("race", ["replay", "same_category", "partition_budget", "mixed_context"])
async def test_concurrent_writes_are_serialized(
    client, general, session_factory, integration_engine, race
):
    first = general.payload(observed_duration_seconds=200)
    changes = {
        "replay": {},
        "same_category": {"client_metric_id": str(uuid4())},
        "partition_budget": {"client_metric_id": str(uuid4()), "observed_category": "video"},
        "mixed_context": {
            "client_metric_id": str(uuid4()),
            "observed_category": "video",
            "capture_context": None,
        },
    }
    second = {**first, **changes[race]}
    results = await contend(
        general,
        session_factory,
        integration_engine,
        [
            lambda: general.post(first),
            lambda: general.post(second),
        ],
    )
    assert sorted(r.status_code for r in results) == (
        [200, 201] if race == "replay" else [201, 409]
    )
    if race == "replay":
        assert results[0].json()["metric"] == results[1].json()["metric"]
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(UsageMetric)
                .where(UsageMetric.profile_id == general.owner_id)
            )
            == 1
        )


async def test_revocation_race_and_regrant_cannot_replay_old_epoch(
    client, general, session_factory, integration_engine
):
    body = general.payload()
    results = await contend(
        general,
        session_factory,
        integration_engine,
        [
            lambda: general.post(body),
            lambda: set_consent(client, general.token, "usage_metrics_processing", "revoked"),
        ],
    )
    assert results[0].status_code in (201, 403)
    assert results[1].status_code == 201
    assert (await general.post(body)).status_code == 403
    assert (
        await set_consent(client, general.token, "usage_metrics_processing", "granted")
    ).status_code == 201
    assert (await general.post(body)).status_code == 403


async def test_owner_lock_does_not_block_another_owner(client, general, session_factory):
    other_id, other_token = await create_session(client)
    async with session_factory() as db:
        db.add(
            ConsentEvent(
                profile_id=UUID(other_id),
                consent_type=ConsentType.USAGE_METRICS_PROCESSING,
                action=ConsentAction.GRANTED,
                notice_version=settings.usage_metrics_general_notice_version,
                occurred_at=general.begin - timedelta(minutes=1),
            )
        )
        await db.commit()
    async with session_factory() as locker:
        await locker.scalar(
            select(AnonymousProfile.id)
            .where(AnonymousProfile.id == general.owner_id)
            .with_for_update()
        )
        result = await asyncio.wait_for(
            client.post(PATH, headers=authorization(other_token), json=general.payload()), 5
        )
        assert result.status_code == 201, result.text
        assert result.json()["metric"]["guiding_intention_id"] is None
        await locker.rollback()


async def test_context_and_exclusion_round_trip_without_schema_changes(general, session_factory):
    response = await general.post(general.payload(coverage_complete=None))
    assert response.status_code == 201, response.text
    metric = response.json()["metric"]
    assert metric["guiding_intention_id"] == str(general.guiding_id)
    assert response.json()["intervention"] is None
    async with session_factory() as db:
        row = await db.get(UsageMetric, UUID(metric["id"]))
        assert row.context_type == "general_usage_v1"
        assert row.feature_snapshot is None
        assert row.feature_exclusion_reason == "invalid_context"
        assert (
            await db.scalar(text("SELECT version_num FROM alembic_version"))
            == settings.expected_db_revision
        )


async def test_general_capture_races_with_delayed_focus_resume(
    client, general, session_factory, integration_engine, monkeypatch
):
    clock = Mock()
    clock.now.return_value = general.begin
    for module in (focus_routes, focus):
        monkeypatch.setattr(module, "datetime", clock)
    started = await client.post(
        "/api/v1/focus-sessions", headers=general.headers, json=focus_payload()
    )
    assert started.status_code == 201, started.text
    url = f"/api/v1/focus-sessions/{started.json()['id']}/events"
    clock.now.return_value = general.begin + timedelta(minutes=5)
    paused = await client.post(
        url,
        headers=general.headers,
        json={
            "client_event_id": str(uuid4()),
            "action": "pause",
        },
    )
    assert paused.status_code == 201, paused.text
    clock.now.return_value = general.begin + timedelta(minutes=12)
    body = base_payload(
        window_start=(general.begin + timedelta(minutes=5)).isoformat(),
        window_end=(general.begin + timedelta(minutes=10)).isoformat(),
    )
    results = await contend(
        general,
        session_factory,
        integration_engine,
        [
            lambda: general.post(body),
            lambda: client.post(
                url,
                headers=general.headers,
                json={
                    "client_event_id": str(uuid4()),
                    "action": "resume",
                    "occurred_at": (general.begin + timedelta(minutes=7)).isoformat(),
                },
            ),
        ],
    )
    assert sorted(r.status_code for r in results) == [201, 409]
