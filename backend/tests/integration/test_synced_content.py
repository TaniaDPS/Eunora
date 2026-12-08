from datetime import date
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy.exc import IntegrityError

from alembic import command
from app.models import AgendaItem, Goal, GoalTask, Habit
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.integration.test_legacy_category_migration import reflect
from tests.integration.test_session_write_authorization import commit_in_order
from tests.integration.test_synced_titles import login, register
from tests.test_agenda import agenda_payload, planning_payload
from tests.test_goals import goal_payload, task_payload
from tests.test_habits import habit_payload
from tests.test_synced_content import AGENDA, GOALS, HABITS, create, patch, version

pytestmark = pytest.mark.integration


async def test_two_devices_conflict_backfill_and_revoked_content_read(
    client, session_factory, monkeypatch
):
    profile_id, token = await create_session(client)
    owner = authorization(token)
    legacy_body = goal_payload()
    goal = await create(client, GOALS, owner, legacy_body)
    detail = f"{GOALS}/{goal['id']}"
    task = await create(client, detail + "/tasks", owner, task_payload())
    task_detail = f"{detail}/tasks/{task['id']}"
    credentials = await register(client, owner)
    device = await login(client, credentials, profile_id)
    async with session_factory() as db:
        fingerprint = (await db.get(Goal, UUID(goal["id"]))).creation_fingerprint

    first, stale = await commit_in_order(
        session_factory,
        monkeypatch,
        lambda: client.patch(
            detail,
            headers=version(owner, goal),
            json={"category": "study", "timeframe": {"mode": "thisWeek"}},
        ),
        lambda: client.patch(detail, headers=version(device, goal), json={"category": "work"}),
    )
    assert first.status_code == 200 and stale.status_code == 409
    assert (await client.get(detail, headers=device)).json() == first.json()
    cleared = await patch(client, detail, version(device, first.json()), {"category": None})
    backfill = {
        "content_if_missing": {
            "title": "Original",
            "category": "other",
            "timeframe": {"mode": "continuous"},
        }
    }
    filled = await patch(client, detail, owner, backfill)
    assert filled["category"] is None and filled["cleared_content_fields"] == ["category"]
    assert filled["timeframe"] == cleared["timeframe"] and filled["title"] == "Original"
    assert (await patch(client, detail, owner, backfill)) == filled
    assert (await client.post(GOALS, headers=device, json=legacy_body)).json() == filled
    async with session_factory() as db:
        assert (await db.get(Goal, UUID(goal["id"]))).creation_fingerprint == fingerprint

    revoked, rejected = await commit_in_order(
        session_factory,
        monkeypatch,
        lambda: client.delete("/api/v1/sessions/me", headers=owner),
        lambda: client.patch(
            task_detail, headers=owner, json={"content_if_missing": {"title": "Revoked"}}
        ),
    )
    assert revoked.status_code == 204 and rejected.status_code == 401
    assert (await client.get(task_detail, headers=device)).json()["title"] is None
    recovered = await patch(
        client, task_detail, device, {"content_if_missing": {"title": "Task from original device"}}
    )
    assert recovered["id"] == task["id"] and recovered["title"] == "Task from original device"

    # Logout racing a GET must also prevent the already authenticated read.
    third = await login(client, credentials, profile_id)
    revoked, rejected = await commit_in_order(
        session_factory,
        monkeypatch,
        lambda: client.delete("/api/v1/sessions/me", headers=third),
        lambda: client.get(task_detail, headers=third),
    )
    assert revoked.status_code == 204 and rejected.status_code == 401


async def test_postgres_owned_agenda_link_and_profile_deletion(client, session_factory):
    _, token = await create_session(client)
    owner = authorization(token)
    _, other_token = await create_session(client)
    other = authorization(other_token)
    base = AGENDA + "/items"
    await register(client, owner)
    goal = await create(client, GOALS, owner, goal_payload(category="study"))
    foreign = await create(client, GOALS, other, goal_payload())
    task = await create(client, f"{GOALS}/{goal['id']}/tasks", owner, task_payload(title="Task"))
    habit = await create(client, HABITS, owner, habit_payload(goal_id=goal["id"], category="work"))
    item = await create(
        client, base, owner, agenda_payload(goal_id=goal["id"], title="Private activity")
    )
    planned = await create(client, base, owner, planning_payload(task))
    detail = f"{base}/{item['id']}"
    assert (
        await client.patch(detail, headers=version(owner, item), json={"goal_id": foreign["id"]})
    ).status_code == 404
    assert (await client.get(detail, headers=other)).status_code == 404
    goal_detail = f"{GOALS}/{goal['id']}"
    assert (await client.delete(goal_detail, headers=owner)).status_code == 204
    assert (await client.get(f"{HABITS}/{habit['id']}", headers=owner)).json()["goal_id"] is None
    assert (await client.get(detail, headers=owner)).json()["goal_id"] == goal["id"]
    assert (await client.get(f"{base}/{planned['id']}", headers=owner)).json()["task"][
        "title"
    ] == "Task"
    assert (await client.delete("/api/v1/profiles/me", headers=owner)).status_code == 200
    async with session_factory() as db:
        for model, row in ((Goal, goal), (GoalTask, task), (Habit, habit), (AgendaItem, item)):
            assert await db.get(model, UUID(row["id"])) is None
        assert await db.get(Goal, UUID(foreign["id"])) is not None


def test_migration_0030_preserves_rows_fingerprints_and_relationships(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261207_0030")
    names = ("goals", "goal_tasks", "habits", "agenda_items")
    goals, tasks, habits, agenda = old_tables = [reflect(database.engine, name) for name in names]
    profiles = reflect(database.engine, "anonymous_profiles")
    owner, other, goal, other_goal, task, habit, item = (uuid4() for _ in range(7))
    label = {"label_kind": "custom_local", "creation_fingerprint": "a" * 64}
    with database.engine.begin() as db:
        for identifier in (owner, other):
            db.execute(profiles.insert().values(id=identifier, improvement_areas=[]))
        for profile, identifier in ((owner, goal), (other, other_goal)):
            db.execute(
                goals.insert().values(
                    id=identifier,
                    profile_id=profile,
                    client_goal_id=uuid4(),
                    title="BE-5 goal",
                    **label,
                )
            )
        db.execute(
            tasks.insert().values(
                id=task, profile_id=owner, goal_id=goal, client_task_id=uuid4(), position=3, **label
            )
        )
        db.execute(
            habits.insert().values(
                id=habit,
                profile_id=owner,
                goal_id=goal,
                client_habit_id=uuid4(),
                title="BE-5 habit",
                frequency_type="daily",
                weekdays_mask=0,
                is_active=True,
                time_zone="UTC",
                **label,
            )
        )
        db.execute(
            agenda.insert().values(
                id=item,
                profile_id=owner,
                client_agenda_item_id=uuid4(),
                source_kind="personal_activity",
                scheduled_date=date(2026, 12, 8),
                time_zone="UTC",
                position=1,
                **label,
            )
        )
        before = [db.execute(sa.select(table).order_by(table.c.id)).all() for table in old_tables]

    command.upgrade(database.config, "20261207_0031")
    command.check(database.config)
    latest = [reflect(database.engine, name) for name in names]
    with database.engine.begin() as db:
        for old, new, rows in zip(old_tables, latest, before, strict=True):
            old_columns = [new.c[column.name] for column in old.c]
            assert db.execute(sa.select(*old_columns).order_by(new.c.id)).all() == rows
            for row in db.execute(sa.select(new)).mappings():
                assert all(row[column.name] is None for column in new.c if column.name not in old.c)
        db.execute(latest[0].update().values(category="study"))
        db.execute(latest[1].update().values(title="BE-15 task"))
        db.execute(latest[2].update().values(category="work"))
        db.execute(latest[3].update().values(goal_id=goal, title="BE-15 activity"))
    with pytest.raises(IntegrityError), database.engine.begin() as db:
        db.execute(latest[3].update().values(goal_id=other_goal))
    command.downgrade(database.config, "20261207_0030")
    with database.engine.connect() as db:
        for old, rows in zip(old_tables, before, strict=True):
            restored = reflect(database.engine, old.name)
            assert list(restored.c.keys()) == list(old.c.keys())
            assert db.execute(sa.select(restored).order_by(restored.c.id)).all() == rows
