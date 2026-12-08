"""BE-S24 guarantees on PostgreSQL, executed exclusively in CI for this delivery."""

import asyncio
import hashlib
import json
from datetime import UTC, datetime
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from alembic import command
from app.models import AnonymousProfile, Goal, GoalTask, Habit, HabitCompletion
from tests.dataset_support import candidate_entities
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.test_goals import goal_payload, task_payload
from tests.test_habits import habit_payload

pytestmark = pytest.mark.integration
PATH = "/api/v1/goals"
OLD_HEAD = "20261029_0009"
HEAD = "20261207_0031"


async def new_goal(client, token, **changes):
    response = await client.post(PATH, headers=authorization(token), json=goal_payload(**changes))
    assert response.status_code == 201, response.text
    return response.json()


async def test_postgres_goals_tasks_habit_history_ownership_constraints_and_cascade(
    client, session_factory
):
    owner_id, token = await create_session(client)
    other_id, other_token = await create_session(client)
    headers = authorization(token)
    goal = await new_goal(client, token)
    url = f"{PATH}/{goal['id']}"
    body = task_payload()
    response = await client.post(url + "/tasks", headers=headers, json=body)
    assert response.status_code == 201
    task = response.json()
    task_url = url + "/tasks/" + task["id"]
    assert (
        await client.patch(task_url, headers=headers, json={"is_completed": True})
    ).status_code == 200
    detail = (await client.get(url, headers=headers)).json()
    assert (detail["total_tasks"], detail["completed_tasks"], detail["progress_percentage"]) == (
        1,
        1,
        100,
    )
    assert detail["completed_at"] is None
    assert (await client.patch(url, headers=headers, json={"is_completed": True})).json()[
        "completed_at"
    ]
    assert (await client.patch(url, headers=headers, json={"is_completed": False})).json()[
        "completed_at"
    ] is None
    habit_body = habit_payload(goal_id=goal["id"])
    response = await client.post("/api/v1/habits", headers=headers, json=habit_body)
    assert response.status_code == 201
    habit = response.json()
    habit_url = "/api/v1/habits/" + habit["id"]
    completion = await client.post(
        habit_url + "/completions",
        headers=headers,
        json={"client_completion_id": str(uuid4()), "completed_on": "2020-01-01"},
    )
    assert completion.status_code == 201
    foreign_goal = await new_goal(client, other_token)
    for foreign_id in (foreign_goal["id"], str(uuid4())):
        assert (
            await client.patch(habit_url, headers=headers, json={"goal_id": foreign_id})
        ).status_code == 404
    for model, resource_id in ((GoalTask, task["id"]), (Habit, habit["id"])):
        async with session_factory() as db:
            item = await db.get(model, UUID(resource_id))
            item.goal_id = UUID(foreign_goal["id"])
            with pytest.raises(IntegrityError):
                await db.commit()
            await db.rollback()
    # A valid goal_id cannot be paired with a forged owner either.
    async with session_factory() as db:
        db.add(
            GoalTask(
                profile_id=UUID(other_id),
                goal_id=UUID(goal["id"]),
                client_task_id=uuid4(),
                creation_fingerprint="0" * 64,
                label_kind="custom_local",
                position=0,
            )
        )
        with pytest.raises(IntegrityError):
            await db.commit()
        await db.rollback()
    assert (await client.delete(task_url, headers=headers)).status_code == 204
    assert (await client.get(url, headers=headers)).json()["total_tasks"] == 0
    replay = await client.post(url + "/tasks", headers=headers, json=body)
    assert replay.status_code == 200 and replay.json()["completed_at"] is not None
    assert (await client.delete(url, headers=headers)).status_code == 204
    assert (await client.get(habit_url, headers=headers)).json()["goal_id"] is None
    assert (
        await client.get(
            habit_url + "/completions",
            headers=headers,
            params={"from": "2020-01-01", "to": "2020-01-01"},
        )
    ).json() == [completion.json()]
    habit_replay = await client.post("/api/v1/habits", headers=headers, json=habit_body)
    assert habit_replay.status_code == 200 and habit_replay.json()["id"] == habit["id"]
    assert habit_replay.json()["goal_id"] is None
    assert (
        await client.patch(habit_url, headers=headers, json={"goal_id": None})
    ).status_code == 200
    assert (
        await client.patch(habit_url, headers=headers, json={"goal_id": goal["id"]})
    ).status_code == 409
    # Restore an existing historical link through SQL solely to exercise multi-path cascades.
    async with session_factory() as db:
        (await db.get(Habit, UUID(habit["id"]))).goal_id = UUID(goal["id"])
        await db.commit()
    assert (await client.delete("/api/v1/profiles/me", headers=headers)).status_code == 200
    async with session_factory() as db:
        for model in (Goal, GoalTask, Habit, HabitCompletion):
            assert (
                await db.scalar(
                    sa.select(sa.func.count())
                    .select_from(model)
                    .where(model.profile_id == UUID(owner_id))
                )
                == 0
            )
        assert await db.get(AnonymousProfile, UUID(other_id)) is not None
        assert await db.get(Goal, UUID(foreign_goal["id"])) is not None


@pytest.mark.parametrize(
    "scenario",
    [
        "goal_replay",
        "goal_conflict",
        "task_replay",
        "task_conflict",
        "task_other_goal",
        "mark_goal",
        "mark_task",
        "reopen_goal",
        "reopen_task",
        "archive_task_create",
        "archive_habit_link",
    ],
)
async def test_postgres_concurrent_owner_lock_idempotency_and_archive(
    client, session_factory, integration_engine, scenario
):
    owner_id, token = await create_session(client)
    headers = authorization(token)
    if scenario.startswith("goal_"):
        body = goal_payload()
        requests = [
            ("POST", PATH, body),
            (
                "POST",
                PATH,
                body if scenario == "goal_replay" else {**body, "label_key": "another.goal"},
            ),
        ]
    else:
        goal = await new_goal(client, token)
        url = f"{PATH}/{goal['id']}"
        body = task_payload()
        if scenario.startswith("task_"):
            second_url = url + "/tasks"
            if scenario == "task_other_goal":
                second_url = f"{PATH}/{(await new_goal(client, token))['id']}/tasks"
            requests = [
                ("POST", url + "/tasks", body),
                (
                    "POST",
                    second_url,
                    {**body, "position": 1} if scenario == "task_conflict" else body,
                ),
            ]
        elif scenario.startswith(("mark_", "reopen_")):
            if scenario.endswith("_task"):
                task = (await client.post(url + "/tasks", headers=headers, json=body)).json()
                url += "/tasks/" + task["id"]
            if scenario.startswith("reopen_"):
                assert (
                    await client.patch(url, headers=headers, json={"is_completed": True})
                ).status_code == 200
            requests = [("PATCH", url, {"is_completed": scenario.startswith("mark_")})] * 2
        elif scenario == "archive_task_create":
            requests = [("DELETE", url, None), ("POST", url + "/tasks", body)]
        else:
            requests = [
                ("DELETE", url, None),
                ("POST", "/api/v1/habits", habit_payload(goal_id=goal["id"])),
            ]
    event = asyncio.Event()
    attempts = 0

    def observe(_conn, _cursor, sql, _params, _context, _many):
        nonlocal attempts
        if "FOR UPDATE" in sql and "anonymous_profiles.id" in sql:
            attempts += 1
            if attempts == 2:
                event.set()

    tasks = []
    async with session_factory() as locker:
        await locker.scalar(
            sa.select(AnonymousProfile.id)
            .where(AnonymousProfile.id == UUID(owner_id))
            .with_for_update()
        )
        sa.event.listen(integration_engine.sync_engine, "before_cursor_execute", observe)
        try:
            tasks = [
                asyncio.create_task(
                    client.request(
                        method, url, headers=headers, **({"json": body} if body is not None else {})
                    )
                )
                for method, url, body in requests
            ]
            await asyncio.wait_for(event.wait(), 10)
            assert all(not task.done() for task in tasks)
            await locker.commit()
            responses = await asyncio.wait_for(asyncio.gather(*tasks), 10)
        finally:
            sa.event.remove(integration_engine.sync_engine, "before_cursor_execute", observe)
            for task in tasks:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
    statuses = sorted(r.status_code for r in responses)
    if scenario.startswith(("mark_", "reopen_")):
        assert statuses == [200, 200]
        assert responses[0].json()["completed_at"] == responses[1].json()["completed_at"]
    elif scenario.startswith("archive_"):
        assert responses[0].status_code == 204
        assert responses[1].status_code in (201, 409)
        if scenario == "archive_habit_link" and responses[1].status_code == 201:
            created = responses[1].json()
            habit = await client.get(f"/api/v1/habits/{created['id']}", headers=headers)
            assert habit.json()["goal_id"] is None
        # Once archived, all later new relations are rejected, independent of winner.
        method, target, _ = requests[1]
        fresh = (
            task_payload()
            if scenario == "archive_task_create"
            else habit_payload(goal_id=goal["id"])
        )
        assert (
            await client.request(method, target, headers=headers, json=fresh)
        ).status_code == 409
    else:
        assert statuses == ([200, 201] if scenario.endswith("replay") else [201, 409])
        model = Goal if scenario.startswith("goal_") else GoalTask
        async with session_factory() as db:
            assert (
                await db.scalar(
                    sa.select(sa.func.count())
                    .select_from(model)
                    .where(model.profile_id == UUID(owner_id))
                )
                == 1
            )


def previous_snapshot(engine, tables):
    data = {}
    with engine.connect() as db:
        for name in tables:
            table = sa.Table(name, sa.MetaData(), autoload_with=engine)
            # Compare the BE-S23 shape even after goal_id is introduced.
            columns = [
                c
                for c in table.c
                if not (name == "habits" and c.name == "goal_id")
                and not (name == "habits" and c.name in {"category", "cleared_content_mask"})
                and not (name == "usage_metrics" and c.name == "coverage_complete")
                and not (name == "consent_events" and c.name == "client_event_id")
                and not (name == "personal_messages" and c.name == "client_message_id")
            ]
            if name == "anonymous_profiles" and "display_name" not in table.c:
                columns.append(sa.null().label("display_name"))
            if name == "accounts" and "google_sub" not in table.c:
                columns.append(sa.null().label("google_sub"))
            if name == "habits" and "title" not in table.c:
                columns.append(sa.null().label("title"))
            data[name] = sorted(repr(tuple(row)) for row in db.execute(sa.select(*columns)))
    return data


def test_upgrade_0009_preserves_all_prior_data_habit_fingerprint_and_downgrade(migration_database):
    database = migration_database
    command.upgrade(database.config, OLD_HEAD)
    e = candidate_entities()
    with Session(database.engine, expire_on_commit=False) as db:
        profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
        db.execute(profiles.insert().values(id=e.profile.id, improvement_areas=[]))
        # Seed the actual historical schema, without columns introduced later.
        metric_table = sa.Table("usage_metrics", sa.MetaData(), autoload_with=database.engine)
        db.execute(
            metric_table.insert().values(
                **{column.name: getattr(e.metric, column.name) for column in metric_table.columns}
            )
        )
        consent_table = sa.Table("consent_events", sa.MetaData(), autoload_with=database.engine)
        for event in e.consents:
            db.execute(
                consent_table.insert().values(
                    **{
                        column.name: (
                            getattr(event, column.name).name
                            if column.name in {"consent_type", "action"}
                            else getattr(event, column.name)
                        )
                        for column in consent_table.columns
                    }
                )
            )
        db.commit()
    metadata = sa.MetaData()
    habits = sa.Table("habits", metadata, autoload_with=database.engine)
    completions = sa.Table("habit_completions", metadata, autoload_with=database.engine)
    from app.schemas.habits import HabitCreate

    body = habit_payload()
    canonical = json.dumps(
        HabitCreate.model_validate(body).model_dump(
            mode="json", exclude={"client_habit_id", "goal_id", "title", "category"}
        ),
        sort_keys=True,
        separators=(",", ":"),
    )
    digest = hashlib.sha256(canonical.encode()).hexdigest()
    habit_id = uuid4()
    with database.engine.begin() as db:
        db.execute(
            habits.insert().values(
                id=habit_id,
                client_habit_id=UUID(body["client_habit_id"]),
                profile_id=e.profile.id,
                creation_fingerprint=digest,
                label_kind="preset",
                label_key=body["label_key"],
                frequency_type="daily",
                weekdays_mask=0,
                time_zone="UTC",
                is_active=True,
            )
        )
        db.execute(
            completions.insert().values(
                id=uuid4(),
                client_completion_id=uuid4(),
                profile_id=e.profile.id,
                habit_id=habit_id,
                completed_on=datetime(2020, 1, 1).date(),
                recorded_at=datetime.now(UTC),
            )
        )
    previous = [
        name for name in sa.inspect(database.engine).get_table_names() if name != "alembic_version"
    ]
    before = previous_snapshot(database.engine, previous)
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert previous_snapshot(database.engine, previous) == before
    inspector = sa.inspect(database.engine)
    assert {"ix_goals_profile_id", "ix_goals_profile_state_created"} <= {
        i["name"] for i in inspector.get_indexes("goals")
    }
    assert "ix_tasks_profile_goal_order" in {i["name"] for i in inspector.get_indexes("goal_tasks")}
    assert "ix_habits_profile_goal" in {i["name"] for i in inspector.get_indexes("habits")}
    assert "fk_habit_owned_goal" in {fk["name"] for fk in inspector.get_foreign_keys("habits")}
    with Session(database.engine) as db:
        historical = db.get(Habit, habit_id)
        assert historical.goal_id is None and historical.creation_fingerprint == digest
        goal = Goal(
            profile_id=e.profile.id,
            client_goal_id=uuid4(),
            creation_fingerprint="0" * 64,
            label_kind="custom_local",
        )
        db.add(goal)
        db.flush()
        gid = goal.id
        historical.goal_id = gid
        db.add(
            GoalTask(
                profile_id=e.profile.id,
                goal_id=gid,
                client_task_id=uuid4(),
                creation_fingerprint="0" * 64,
                label_kind="custom_local",
                position=0,
            )
        )
        db.commit()
    # Linking through the ORM intentionally changes the habit's updated_at.
    # Downgrade/reupgrade must preserve this new state, including that timestamp.
    before_downgrade = previous_snapshot(database.engine, previous)
    goals = sa.Table("goals", sa.MetaData(), autoload_with=database.engine)
    tasks = sa.Table("goal_tasks", sa.MetaData(), autoload_with=database.engine)
    for table, changes in (
        (goals, {"label_kind": "preset", "label_key": None}),
        (goals, {"label_kind": "unknown"}),
        (tasks, {"position": -1}),
        (tasks, {"label_kind": "custom_local", "label_key": "unexpected"}),
    ):
        with pytest.raises(IntegrityError), database.engine.begin() as db:
            db.execute(table.update().values(**changes))
    with pytest.raises(IntegrityError), database.engine.begin() as db:
        db.execute(goals.delete())  # Linked habits prevent an accidental physical goal delete.
    command.downgrade(database.config, OLD_HEAD)
    assert not {"goals", "goal_tasks"} & set(sa.inspect(database.engine).get_table_names())
    assert "goal_id" not in {c["name"] for c in sa.inspect(database.engine).get_columns("habits")}
    assert previous_snapshot(database.engine, previous) == before_downgrade
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert previous_snapshot(database.engine, previous) == before_downgrade


def test_empty_installation_has_single_head_and_matches_models(migration_database):
    command.upgrade(migration_database.config, "head")
    command.check(migration_database.config)
    with migration_database.engine.connect() as db:
        assert db.scalar(sa.text("SELECT version_num FROM alembic_version")) == HEAD
