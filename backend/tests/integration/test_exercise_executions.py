import asyncio
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy import func, select

from alembic import command
from app.core.config import settings
from app.models import ExerciseExecution
from tests.integration.test_agenda import snapshot
from tests.integration.test_intervention_responses import (
    authorization,
    create_intervention,
    create_session,
)
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)

pytestmark = pytest.mark.integration


def test_migration_preserves_existing_data_and_matches_metadata(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261108_0017")
    tables = [
        name for name in sa.inspect(database.engine).get_table_names() if name != "alembic_version"
    ]
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=uuid4(), improvement_areas=[]))
    before = snapshot(database.engine, tables)
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, tables) == before
    with database.engine.connect() as db:
        assert (
            db.scalar(sa.text("SELECT version_num FROM alembic_version"))
            == settings.expected_db_revision
            == "20261207_0029"
        )
        assert db.scalar(sa.text("SELECT count(*) FROM exercise_executions")) == 0
    command.downgrade(database.config, "20261108_0017")
    assert snapshot(database.engine, tables) == before
    assert "exercise_executions" not in sa.inspect(database.engine).get_table_names()
    command.upgrade(database.config, "head")
    command.check(database.config)


def start_payload(**changes):
    return {
        "exercise_id": "breathing",
        "started_at": (datetime.now(UTC) - timedelta(seconds=30)).isoformat(),
        **changes,
    }


def finish_payload(**changes):
    return {
        "client_finish_id": str(uuid4()),
        "status": "completed",
        "ended_at": datetime.now(UTC).isoformat(),
        "effective_seconds": 20,
        **changes,
    }


async def test_acceptance_is_not_execution_and_lost_ack_replay_counts_once(client, session_factory):
    profile_id, intervention_id, token = await create_intervention(client)
    headers = authorization(token)
    accepted = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=headers,
        json={"client_response_id": str(uuid4()), "action": "accepted"},
    )
    assert accepted.status_code == 200
    assert (await client.get("/api/v1/exercise-executions", headers=headers)).json() == []
    path = f"/api/v1/exercise-executions/{uuid4()}"
    start = start_payload(intervention_id=str(intervention_id))
    responses = await asyncio.gather(
        *(client.put(path, headers=headers, json=start) for _ in range(2))
    )
    assert [r.status_code for r in responses] == [201, 201]
    assert all(r.json()["status"] == "active" for r in responses)
    finish = finish_payload(result={"perceived_helpfulness": 4})
    responses = await asyncio.gather(
        *(client.patch(path + "/finish", headers=headers, json=finish) for _ in range(2))
    )
    assert [r.status_code for r in responses] == [200, 200]
    assert responses[0].json() == responses[1].json()
    assert (await client.put(path, headers=headers, json=start)).json()["status"] == "completed"
    reopened = await client.get(path, headers=headers)
    assert reopened.json() == responses[0].json()
    async with session_factory() as db:
        rows = (
            await db.scalars(
                select(ExerciseExecution).where(ExerciseExecution.profile_id == profile_id)
            )
        ).all()
        assert len(rows) == 1 and rows[0].effective_seconds == 20
        assert rows[0].intervention_id == intervention_id and rows[0].result == {
            "perceived_helpfulness": 4
        }
    conflict = await client.patch(
        path + "/finish", headers=headers, json={**finish, "status": "abandoned"}
    )
    assert conflict.status_code == 409
    assert (
        await client.put(path, headers=headers, json={**start, "exercise_id": "walk"})
    ).status_code == 409
    assert (await client.get(f"/api/v1/interventions/{intervention_id}", headers=headers)).json()[
        "status"
    ] == "accepted"


async def test_owner_references_history_abandonment_and_profile_cascade(client, session_factory):
    profile_id, token = await create_session(client)
    other_profile_id, other_intervention, other_token = await create_intervention(client)
    headers, other = authorization(token), authorization(other_token)
    path = f"/api/v1/exercise-executions/{uuid4()}"
    for field in ("intervention_id", "focus_session_id"):
        identifier = str(other_intervention) if field == "intervention_id" else str(uuid4())
        assert (
            await client.put(path, headers=headers, json=start_payload(**{field: identifier}))
        ).status_code == 404
    start = start_payload(exercise_id="mentalDump")
    assert (await client.put(path, headers=headers, json=start)).status_code == 201
    assert (await client.get(path, headers=other)).status_code == 404
    assert (
        await client.patch(path + "/finish", headers=other, json=finish_payload())
    ).status_code == 404
    assert (await client.get(path)).status_code == 401
    assert (await client.get("/api/v1/exercise-executions", headers=other)).json() == []
    assert (
        await client.patch(
            path + "/finish",
            headers=headers,
            json=finish_payload(status="abandoned", effective_seconds=None),
        )
    ).status_code == 200
    page = await client.get("/api/v1/exercise-executions?limit=1&offset=0", headers=headers)
    assert page.headers["X-Total-Count"] == "1" and page.json()[0]["status"] == "abandoned"
    assert page.json()[0]["effective_seconds"] is None
    assert (
        await client.get("/api/v1/exercise-executions?limit=1&offset=1", headers=headers)
    ).json() == []
    # UUIDs are profile scoped, including a coincidentally identical client UUID.
    assert (await client.put(path, headers=other, json=start)).status_code == 201
    assert (await client.delete("/api/v1/profiles/me", headers=headers)).status_code == 200
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(ExerciseExecution)
                .where(ExerciseExecution.profile_id == profile_id)
            )
            == 0
        )
        assert (
            await db.get(ExerciseExecution, (UUID(path.rsplit("/", 1)[1]), other_profile_id))
            is not None
        )


@pytest.mark.parametrize(
    "change",
    [
        {"effective_seconds": 100},
        {"ended_at": "2020-01-01T00:00:00Z"},
        {"ended_at": (datetime.now(UTC) + timedelta(hours=1)).isoformat()},
        {"note": "private reflection"},
        {"result": {"note": "private reflection"}},
    ],
)
async def test_invalid_finish_never_changes_active_execution(client, change):
    _, token = await create_session(client)
    headers = authorization(token)
    path = f"/api/v1/exercise-executions/{uuid4()}"
    assert (await client.put(path, headers=headers, json=start_payload())).status_code == 201
    assert (
        await client.patch(path + "/finish", headers=headers, json=finish_payload(**change))
    ).status_code == 422
    assert (await client.get(path, headers=headers)).json()["status"] == "active"


async def test_focus_reference_and_catalog_are_real(client):
    _, token = await create_session(client)
    headers = authorization(token)
    focus = await client.post(
        "/api/v1/focus-sessions",
        headers=headers,
        json={
            "client_focus_id": str(uuid4()),
            "planned_duration_seconds": 300,
            "category": "work",
            "category_taxonomy_version": "categories-provisional-v1",
        },
    )
    assert focus.status_code == 201, focus.text
    path = f"/api/v1/exercise-executions/{uuid4()}"
    body = start_payload(focus_session_id=focus.json()["id"])
    assert (await client.put(path, headers=headers, json=body)).json()[
        "focus_session_id"
    ] == focus.json()["id"]
    catalog = (await client.get("/api/v1/exercises", headers=headers)).json()
    assert len(catalog) == 12 and len({row["id"] for row in catalog}) == 12


async def test_future_start_is_rejected(client):
    _, token = await create_session(client)
    body = start_payload(started_at=(datetime.now(UTC) + timedelta(minutes=1)).isoformat())
    assert (
        await client.put(
            f"/api/v1/exercise-executions/{uuid4()}", headers=authorization(token), json=body
        )
    ).status_code == 422
