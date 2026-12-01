import asyncio
from datetime import UTC, datetime, timedelta
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy.exc import IntegrityError

from alembic import command
from app.api.routes import focus as routes
from app.models import FocusEvent, FocusSession
from app.services import focus
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.test_focus_contract import focus_payload
from tests.test_goals import goal_payload, task_payload

pytestmark = pytest.mark.integration
PATH = "/api/v1/focus-sessions"


@pytest.fixture
def clock(monkeypatch):
    value = Mock()
    value.now.return_value = datetime.now(UTC) - timedelta(hours=2)
    monkeypatch.setattr(routes, "datetime", value)
    monkeypatch.setattr(focus, "datetime", value)
    return value


async def test_concurrent_pause_and_finish_replays_persist_once(client, session_factory, clock):
    profile_id, token = await create_session(client)
    headers = authorization(token)
    created = await client.post(PATH, headers=headers, json=focus_payload())
    assert created.status_code == 201
    focus_id = created.json()["id"]
    clock.now.return_value += timedelta(minutes=10)
    event = {
        "client_event_id": str(uuid4()),
        "action": "pause",
        "occurred_at": clock.now.return_value.isoformat(),
    }
    responses = await asyncio.gather(
        *[client.post(f"{PATH}/{focus_id}/events", headers=headers, json=event) for _ in range(3)]
    )
    assert sorted(r.status_code for r in responses) == [200, 200, 201]
    assert all(r.json() == responses[0].json() for r in responses)
    assert (await client.post(PATH, headers=headers, json=focus_payload())).status_code == 409
    clock.now.return_value += timedelta(minutes=5)
    finish = {"client_finish_id": str(uuid4()), "outcome": "completed"}
    results = await asyncio.gather(
        *[client.patch(f"{PATH}/{focus_id}/finish", headers=headers, json=finish) for _ in range(3)]
    )
    assert [r.status_code for r in results] == [200, 200, 200]
    assert all(r.json() == results[0].json() for r in results)
    assert results[0].json()["effective_duration_seconds"] == 600
    async with session_factory() as db:
        events = list(
            await db.scalars(
                sa.select(FocusEvent)
                .where(FocusEvent.focus_session_id == UUID(focus_id))
                .order_by(FocusEvent.sequence)
            )
        )
        assert [e.action for e in events] == ["start", "pause", "completed"]
        assert [e.sequence for e in events] == [1, 2, 3]
        assert all(e.profile_id == UUID(profile_id) for e in events)


@pytest.mark.parametrize("action", ["pause", "finish"])
async def test_small_clock_skew_clamps_in_postgres_and_replays_without_drift(
    client, session_factory, clock, action
):
    _, token = await create_session(client)
    headers = authorization(token)
    created = await client.post(PATH, headers=headers, json=focus_payload())
    focus_id = created.json()["id"]
    clock.now.return_value += timedelta(minutes=10)
    server_time = clock.now.return_value
    requested = (server_time + timedelta(milliseconds=600)).isoformat()
    key = str(uuid4())
    if action == "finish":
        method = client.patch
        path = f"{PATH}/{focus_id}/finish"
        body = {"client_finish_id": key, "outcome": "completed", "ended_at": requested}
    else:
        method = client.post
        path = f"{PATH}/{focus_id}/events"
        body = {"client_event_id": key, "action": "pause", "occurred_at": requested}
    accepted = await method(path, headers=headers, json=body)
    assert accepted.status_code == (200 if action == "finish" else 201), accepted.text
    clock.now.return_value += timedelta(seconds=5)
    replay = await method(path, headers=headers, json=body)
    assert replay.status_code == 200 and replay.json() == accepted.json()
    async with session_factory() as db:
        event = await db.scalar(
            sa.select(FocusEvent).where(FocusEvent.client_event_id == UUID(key))
        )
        assert event is not None
        assert event.occurred_at == event.received_at == server_time
        count = await db.scalar(
            sa.select(sa.func.count())
            .select_from(FocusEvent)
            .where(FocusEvent.focus_session_id == UUID(focus_id))
        )
        assert count == 2


async def test_competing_pause_keys_allow_only_one_transition(client, clock):
    _, token = await create_session(client)
    headers = authorization(token)
    created = await client.post(PATH, headers=headers, json=focus_payload())
    focus_id = created.json()["id"]
    clock.now.return_value += timedelta(minutes=10)
    results = await asyncio.gather(
        *[
            client.post(
                f"{PATH}/{focus_id}/events",
                headers=headers,
                json={"client_event_id": str(uuid4()), "action": "pause"},
            )
            for _ in range(2)
        ]
    )
    assert sorted(r.status_code for r in results) == [201, 409]
    events = await client.get(f"{PATH}/{focus_id}/events", headers=headers)
    assert events.headers["X-Total-Count"] == "2"
    active = await client.get(PATH + "/active", headers=headers)
    assert active.json()["phase"] == "paused_work"


async def test_database_ownership_and_profile_deletion_include_focus_events(
    client, session_factory, clock
):
    owner_id, token = await create_session(client)
    other_id, other_token = await create_session(client)
    headers = authorization(token)
    goal = await client.post("/api/v1/goals", headers=headers, json=goal_payload())
    task = await client.post(
        f"/api/v1/goals/{goal.json()['id']}/tasks", headers=headers, json=task_payload()
    )
    created = await client.post(
        PATH, headers=headers, json=focus_payload(goal_task_id=task.json()["id"])
    )
    assert created.status_code == 201, created.text
    focus_id = UUID(created.json()["id"])
    clock.now.return_value += timedelta(minutes=10)
    assert (
        await client.post(
            f"{PATH}/{focus_id}/events",
            headers=headers,
            json={"client_event_id": str(uuid4()), "action": "pause"},
        )
    ).status_code == 201
    assert (
        await client.get(f"{PATH}/{focus_id}", headers=authorization(other_token))
    ).status_code == 404
    async with session_factory() as db:
        # The composite FK also rejects writes that bypass the HTTP owner checks.
        db.add(
            FocusEvent(
                profile_id=UUID(other_id),
                focus_session_id=focus_id,
                client_event_id=uuid4(),
                sequence=20,
                action="pause",
                phase_after="paused_work",
                occurred_at=clock.now.return_value,
                payload_fingerprint="0" * 64,
            )
        )
        with pytest.raises(IntegrityError) as error:
            await db.commit()
        assert error.value.orig.diag.constraint_name == "fk_focus_event_owned_session"
        await db.rollback()
    assert (await client.delete("/api/v1/profiles/me", headers=headers)).status_code == 200
    async with session_factory() as db:
        assert await db.get(FocusSession, focus_id) is None
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(FocusEvent)
                .where(FocusEvent.profile_id == UUID(owner_id))
            )
        ) == 0


def test_upgrade_keeps_legacy_duration_unknown_and_preserves_rows(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261107_0015")
    metadata = sa.MetaData()
    profiles = sa.Table("anonymous_profiles", metadata, autoload_with=database.engine)
    sessions = sa.Table("focus_sessions", metadata, autoload_with=database.engine)
    profile_id = uuid4()
    started = datetime.now(UTC) - timedelta(hours=1)
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=profile_id, improvement_areas=[]))
        for outcome in ("ACTIVE", "COMPLETED"):
            db.execute(
                sessions.insert().values(
                    id=uuid4(),
                    profile_id=profile_id,
                    client_focus_id=uuid4(),
                    category="study",
                    category_taxonomy_version="categories-provisional-v1",
                    planned_duration_seconds=1800,
                    started_at=started,
                    ended_at=None if outcome == "ACTIVE" else started + timedelta(minutes=30),
                    outcome=outcome,
                )
            )
        before = [
            dict(row) for row in db.execute(sa.select(sessions).order_by(sessions.c.id)).mappings()
        ]
    command.upgrade(database.config, "head")
    command.check(database.config)
    upgraded = sa.Table("focus_sessions", sa.MetaData(), autoload_with=database.engine)
    events = sa.Table("focus_events", sa.MetaData(), autoload_with=database.engine)
    with database.engine.connect() as db:
        rows = list(db.execute(sa.select(upgraded).order_by(upgraded.c.id)).mappings())
        assert [dict(row) for row in rows] == [
            {**row, "timing_version": None, "goal_task_id": None, "agenda_item_id": None}
            for row in before
        ]
        assert db.scalar(sa.select(sa.func.count()).select_from(events)) == 0
    command.upgrade(database.config, "head")
    command.check(database.config)
    command.downgrade(database.config, "20261107_0015")
    with database.engine.connect() as db:
        assert [
            dict(row) for row in db.execute(sa.select(sessions).order_by(sessions.c.id)).mappings()
        ] == before
    command.upgrade(database.config, "head")
    command.check(database.config)
