"""BE-S25 PostgreSQL guarantees; collected locally and executed in PR CI only."""

import asyncio
from datetime import UTC, date, datetime, time
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from alembic import command
from app.api.rate_limits import _subject_digest
from app.models import (
    AgendaItem,
    AnonymousProfile,
    Goal,
    GoalTask,
    Habit,
    HabitCompletion,
    RateLimitBucket,
)
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.integration.test_legacy_category_migration import reflect
from tests.integration.test_rate_limits import enabled_limits as enabled_limits
from tests.test_agenda import DAY, PATH, agenda_payload, planning_payload, seed_calendar
from tests.test_goals import goal_payload, task_payload

pytestmark = pytest.mark.integration
HEAD = "20261207_0031"
OLD_HEAD = "20261030_0010"


async def test_agenda_write_postgres_quota_shared_across_methods_and_scoped_to_owner(
    client, session_factory, enabled_limits
):
    owner_id, token = await create_session(client)
    _, other_token = await create_session(client)
    headers = authorization(token)
    item = await new_item(client, headers, agenda_payload())
    async with session_factory() as db:
        bucket = await db.scalar(
            sa.select(RateLimitBucket).where(
                RateLimitBucket.scope == "agenda-write",
                RateLimitBucket.subject_digest
                == _subject_digest("agenda-write", f"profile:{owner_id}"),
            )
        )
        assert bucket.requests == 1
        bucket.requests = 240
        await db.commit()
    for method, body in (("PATCH", {"is_completed": True}), ("DELETE", None)):
        response = await client.request(
            method,
            PATH + "/items/" + item["id"],
            headers=headers,
            **({"json": body} if body is not None else {}),
        )
        assert response.status_code == 429 and int(response.headers["Retry-After"]) > 0
    result = await client.get(PATH + "/items/" + item["id"], headers=headers)
    assert result.json()["completed_at"] is None and result.json()["archived_at"] is None
    await new_item(client, authorization(other_token), agenda_payload())


async def new_task(client, headers):
    goal = await client.post("/api/v1/goals", headers=headers, json=goal_payload())
    assert goal.status_code == 201
    task = await client.post(
        f"/api/v1/goals/{goal.json()['id']}/tasks", headers=headers, json=task_payload()
    )
    assert task.status_code == 201
    return goal.json(), task.json()


async def new_item(client, headers, body):
    response = await client.post(PATH + "/items", headers=headers, json=body)
    assert response.status_code == 201, response.text
    return response.json()


@pytest.mark.parametrize(
    "original_date,invalid_date,start,end",
    [
        ("2026-03-07", "2026-03-08", "02:10:00", "02:40:00"),
        ("2026-10-31", "2026-11-01", "01:10:00", "01:40:00"),
    ],
)
async def test_clock_change_rejection_preserves_postgres_schedule(
    client, session_factory, original_date, invalid_date, start, end
):
    owner_id, token = await create_session(client)
    headers = authorization(token)
    invalid = agenda_payload(
        scheduled_date=invalid_date, time_zone="America/New_York", start_time=start, end_time=end
    )
    response = await client.post(PATH + "/items", headers=headers, json=invalid)
    assert response.status_code == 422
    async with session_factory() as db:
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(AgendaItem)
                .where(AgendaItem.profile_id == UUID(owner_id))
            )
            == 0
        )
    item = await new_item(client, headers, {**invalid, "scheduled_date": original_date})
    response = await client.patch(
        PATH + "/items/" + item["id"], headers=headers, json={"scheduled_date": invalid_date}
    )
    assert response.status_code == 422
    async with session_factory() as db:
        stored = await db.get(AgendaItem, UUID(item["id"]))
        assert stored.scheduled_date == date.fromisoformat(original_date)
        assert stored.start_time == time.fromisoformat(start)
        assert stored.end_time == time.fromisoformat(end)


async def concurrent_requests(client, session_factory, engine, owner_id, headers, requests):
    """Hold the profile until both real connections have attempted its row lock."""
    ready = asyncio.Event()
    attempts = 0

    def observe(_conn, _cursor, sql, _params, _context, _many):
        nonlocal attempts
        if "FOR UPDATE" in sql and "anonymous_profiles.id" in sql:
            attempts += 1
            if attempts == 2:
                ready.set()

    pending = []
    async with session_factory() as locker:
        await locker.scalar(
            sa.select(AnonymousProfile.id)
            .where(AnonymousProfile.id == UUID(owner_id))
            .with_for_update()
        )
        sa.event.listen(engine.sync_engine, "before_cursor_execute", observe)
        try:
            pending = [
                asyncio.create_task(
                    client.request(
                        method, url, headers=headers, **({"json": body} if body is not None else {})
                    )
                )
                for method, url, body in requests
            ]
            await asyncio.wait_for(ready.wait(), 10)
            assert all(not task.done() for task in pending)
            await locker.commit()
            return await asyncio.wait_for(asyncio.gather(*pending), 10)
        finally:
            sa.event.remove(engine.sync_engine, "before_cursor_execute", observe)
            for task in pending:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*pending, return_exceptions=True)


@pytest.mark.parametrize(
    "scenario",
    [
        "replay",
        "uuid_conflict",
        "same_task",
        "complete",
        "archive_patch",
        "archive_replan",
        "move",
        "profile_delete",
    ],
)
async def test_concurrent_planning_is_serialized(
    client, session_factory, integration_engine, scenario
):
    owner_id, token = await create_session(client)
    headers = authorization(token)
    goal, task = await new_task(client, headers)
    body = planning_payload(task)
    item_url = PATH + "/items"
    if scenario in {"replay", "uuid_conflict", "same_task"}:
        second = body
        if scenario == "uuid_conflict":
            second = {**body, "position": 3}
        elif scenario == "same_task":
            second = planning_payload(task)
        requests = [("POST", item_url, body), ("POST", item_url, second)]
    else:
        item = await new_item(client, headers, body)
        item_url += "/" + item["id"]
        if scenario == "complete":
            requests = [("PATCH", item_url, {"is_completed": True})] * 2
        elif scenario == "move":
            requests = [
                ("PATCH", item_url, {"scheduled_date": day, "start_time": start, "end_time": end})
                for day, start, end in (
                    ("2026-11-03", "08:00:00", "09:00:00"),
                    ("2026-11-04", "10:00:00", "11:00:00"),
                )
            ]
        elif scenario == "profile_delete":
            requests = [
                ("DELETE", "/api/v1/profiles/me", None),
                ("PATCH", item_url, {"is_completed": True}),
            ]
        elif scenario == "archive_patch":
            requests = [("DELETE", item_url, None), ("PATCH", item_url, {"position": 7})]
        else:
            requests = [
                ("DELETE", item_url, None),
                ("POST", PATH + "/items", planning_payload(task)),
            ]
    responses = await concurrent_requests(
        client, session_factory, integration_engine, owner_id, headers, requests
    )
    codes = sorted(r.status_code for r in responses)
    async with session_factory() as db:
        active = await db.scalar(
            sa.select(sa.func.count())
            .select_from(AgendaItem)
            .where(AgendaItem.profile_id == UUID(owner_id), AgendaItem.archived_at.is_(None))
        )
        if scenario in {"replay", "uuid_conflict", "same_task"}:
            assert codes == ([200, 201] if scenario == "replay" else [201, 409])
            assert active == 1
        elif scenario == "complete":
            assert codes == [200, 200]
            assert responses[0].json()["completed_at"] == responses[1].json()["completed_at"]
            original = await db.get(GoalTask, UUID(task["id"]))
            assert original.completed_at is not None
            progress = await client.get(f"/api/v1/goals/{goal['id']}", headers=headers)
            assert progress.json()["progress_percentage"] == 100
        elif scenario == "move":
            assert codes == [200, 200]
            final = (await client.get(item_url, headers=headers)).json()
            assert (final["scheduled_date"], final["start_time"], final["end_time"]) in {
                ("2026-11-03", "08:00:00", "09:00:00"),
                ("2026-11-04", "10:00:00", "11:00:00"),
            }
            assert active == 1
        elif scenario == "profile_delete":
            assert responses[0].status_code == 200
            assert responses[1].status_code in {200, 401}
            assert await db.get(AnonymousProfile, UUID(owner_id)) is None
            assert active == 0
        else:
            assert responses[0].status_code == 204
            assert responses[1].status_code in (
                {200, 409} if scenario == "archive_patch" else {201, 409}
            )
            assert active <= 1
            archived = (await client.get(item_url, headers=headers)).json()
            assert archived["archived_at"] is not None
            assert (await client.patch(item_url, headers=headers, json={})).status_code == 409
            if scenario == "archive_replan" and responses[1].status_code == 409:
                await new_item(client, headers, planning_payload(task))
            original = await db.get(GoalTask, UUID(task["id"]))
            assert original.archived_at is None


async def test_postgres_ownership_constraints_cascade_and_current_task_state(
    client, session_factory
):
    owner_id, token = await create_session(client)
    other_id, other_token = await create_session(client)
    headers = authorization(token)
    goal, task = await new_task(client, headers)
    body = planning_payload(task)
    planned = await new_item(client, headers, body)
    personal = await new_item(client, headers, agenda_payload())
    foreign = await new_item(client, authorization(other_token), agenda_payload())
    errors = []
    for task_id in (task["id"], str(uuid4())):
        errors.append(
            await client.post(
                PATH + "/items",
                headers=authorization(other_token),
                json=planning_payload({"id": task_id}),
            )
        )
    assert [r.status_code for r in errors] == [404, 404]
    assert errors[0].json() == errors[1].json()
    for method in ("GET", "PATCH", "DELETE"):
        results = [
            await client.request(
                method,
                PATH + "/items/" + value,
                headers=authorization(other_token),
                **({"json": {}} if method == "PATCH" else {}),
            )
            for value in (personal["id"], str(uuid4()))
        ]
        assert [r.status_code for r in results] == [404, 404]
        assert results[0].json() == results[1].json()
    values = dict(
        profile_id=UUID(owner_id),
        client_agenda_item_id=uuid4(),
        source_kind="goal_task",
        goal_task_id=UUID(task["id"]),
        scheduled_date=date.fromisoformat(DAY),
        time_zone="UTC",
        position=0,
        creation_fingerprint="0" * 64,
    )
    archived = datetime.now(UTC)
    for changes, constraint in (
        ({}, "uq_agenda_active_task"),
        (
            {
                "archived_at": archived,
                "client_agenda_item_id": UUID(planned["client_agenda_item_id"]),
            },
            "uq_agenda_profile_client",
        ),
        ({"archived_at": archived, "profile_id": UUID(other_id)}, "fk_agenda_owned_task"),
        ({"archived_at": archived, "label_kind": "custom_local"}, "ck_agenda_source"),
        ({"archived_at": archived, "position": -1}, "ck_agenda_position"),
        ({"archived_at": archived, "start_time": time(8)}, "ck_agenda_interval"),
    ):
        async with session_factory() as db:
            db.add(AgendaItem(**{**values, "client_agenda_item_id": uuid4(), **changes}))
            with pytest.raises(IntegrityError) as error:
                await db.commit()
            assert error.value.orig.diag.constraint_name == constraint
            await db.rollback()
    # Completion through the original task is immediately reflected in agenda and filters.
    task_url = f"/api/v1/goals/{goal['id']}/tasks/{task['id']}"
    assert (
        await client.patch(task_url, headers=headers, json={"is_completed": True})
    ).status_code == 200
    read = await client.get(PATH + "/items/" + planned["id"], headers=headers)
    assert read.json()["completed_at"] == read.json()["task"]["completed_at"] is not None
    assert (
        len((await client.get(PATH + "/items", headers=headers, params={"completed": True})).json())
        == 1
    )
    assert (await client.delete("/api/v1/profiles/me", headers=headers)).status_code == 200
    async with session_factory() as db:
        for model in (AgendaItem, GoalTask, Goal):
            assert (
                await db.scalar(
                    sa.select(sa.func.count())
                    .select_from(model)
                    .where(model.profile_id == UUID(owner_id))
                )
                == 0
            )
        assert await db.get(AgendaItem, UUID(foreign["id"])) is not None


def snapshot(engine, tables):
    be15_columns = {
        "goals": {"category", "timeframe_mode", "timeframe_date", "cleared_content_mask"},
        "goal_tasks": {"title"},
        "habits": {"category", "cleared_content_mask"},
        "agenda_items": {
            "title",
            "category",
            "goal_id",
            "estimated_duration_minutes",
            "cleared_content_mask",
        },
    }
    data = {}
    with engine.connect() as db:
        for name in tables:
            table = sa.Table(name, sa.MetaData(), autoload_with=engine)
            columns = [
                column for column in table.c if column.name not in be15_columns.get(name, ())
            ]
            # A historical profile has no display_name column. Compare it as NULL,
            # but keep the actual value after the upgrade to detect invented data.
            if name == "anonymous_profiles" and "display_name" not in table.c:
                columns.append(sa.null().label("display_name"))
            if name == "accounts" and "google_sub" not in table.c:
                columns.append(sa.null().label("google_sub"))
            if name in {"goals", "habits"} and "title" not in table.c:
                columns.append(sa.null().label("title"))
            data[name] = sorted(repr(tuple(row)) for row in db.execute(sa.select(*columns)))
    return data


def test_upgrade_preserves_goals_tasks_habits_and_completions_and_safe_downgrade(
    migration_database,
):
    database = migration_database
    command.upgrade(database.config, OLD_HEAD)
    owner, goal_id, task_id, habit_id = (uuid4() for _ in range(4))
    with Session(database.engine) as db:
        profiles = reflect(database.engine, "anonymous_profiles")
        goals = reflect(database.engine, "goals")
        tasks = reflect(database.engine, "goal_tasks")
        habits = reflect(database.engine, "habits")
        db.execute(profiles.insert().values(id=owner, improvement_areas=[]))
        db.execute(
            goals.insert().values(
                id=goal_id,
                profile_id=owner,
                client_goal_id=uuid4(),
                creation_fingerprint="0" * 64,
                label_kind="custom_local",
            )
        )
        db.flush()
        db.execute(
            tasks.insert().values(
                id=task_id,
                profile_id=owner,
                goal_id=goal_id,
                client_task_id=uuid4(),
                creation_fingerprint="1" * 64,
                label_kind="custom_local",
                position=2,
            )
        )
        db.execute(
            habits.insert().values(
                id=habit_id,
                profile_id=owner,
                goal_id=goal_id,
                client_habit_id=uuid4(),
                creation_fingerprint="2" * 64,
                label_kind="custom_local",
                frequency_type="daily",
                time_zone="America/Santiago",
                weekdays_mask=0,
                is_active=True,
            )
        )
        db.flush()
        db.add(
            HabitCompletion(
                profile_id=owner,
                habit_id=habit_id,
                client_completion_id=uuid4(),
                completed_on=date(2020, 1, 1),
                recorded_at=datetime.now(UTC),
            )
        )
        db.commit()
    previous = [
        name for name in sa.inspect(database.engine).get_table_names() if name != "alembic_version"
    ]
    before = snapshot(database.engine, previous)
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, previous) == before
    inspector = sa.inspect(database.engine)
    assert {"ix_agenda_profile_date_time", "ix_agenda_profile_state", "uq_agenda_active_task"} <= {
        index["name"] for index in inspector.get_indexes("agenda_items")
    }
    assert {"ck_agenda_source", "ck_agenda_interval", "ck_agenda_position"} <= {
        check["name"] for check in inspector.get_check_constraints("agenda_items")
    }
    fk = next(
        fk
        for fk in inspector.get_foreign_keys("agenda_items")
        if fk["name"] == "fk_agenda_owned_task"
    )
    assert fk["constrained_columns"] == ["goal_task_id", "profile_id"]
    assert fk["referred_columns"] == ["id", "profile_id"]
    assert "uq_task_id_profile" in {
        u["name"] for u in inspector.get_unique_constraints("goal_tasks")
    }
    active_index = next(
        i for i in inspector.get_indexes("agenda_items") if i["name"] == "uq_agenda_active_task"
    )
    assert active_index["unique"]
    assert "archived_at IS NULL" in str(active_index["dialect_options"]["postgresql_where"])
    values = dict(
        profile_id=owner,
        client_agenda_item_id=uuid4(),
        source_kind="goal_task",
        goal_task_id=task_id,
        scheduled_date=date(2026, 11, 2),
        time_zone="UTC",
        position=0,
        creation_fingerprint="3" * 64,
    )
    with Session(database.engine) as db:
        db.add(AgendaItem(**values))
        db.commit()
    for changes in (
        {"client_agenda_item_id": uuid4()},
        {"source_kind": "personal_activity", "goal_task_id": None, "label_kind": None},
        {
            "source_kind": "personal_activity",
            "goal_task_id": None,
            "label_kind": "custom_local",
            "start_time": time(23),
            "end_time": time(1),
        },
    ):
        with Session(database.engine) as db:
            db.add(AgendaItem(**{**values, "client_agenda_item_id": uuid4(), **changes}))
            with pytest.raises(IntegrityError):
                db.commit()
    command.downgrade(database.config, OLD_HEAD)
    assert "agenda_items" not in sa.inspect(database.engine).get_table_names()
    assert snapshot(database.engine, previous) == before
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, previous) == before


def test_empty_installation_has_one_head_and_matches_metadata(migration_database):
    command.upgrade(migration_database.config, "head")
    command.check(migration_database.config)
    with migration_database.engine.connect() as db:
        assert db.scalar(sa.text("SELECT version_num FROM alembic_version")) == HEAD
        assert db.scalar(sa.text("SELECT count(*) FROM agenda_items")) == 0


async def test_postgres_calendar_range_query_count_is_constant(client, integration_engine):
    _, token = await create_session(client)
    headers = authorization(token)
    _, task = await new_task(client, headers)
    await new_item(client, headers, planning_payload(task))
    counts = []
    for end in (DAY, "2026-12-02"):
        queries = []

        def observe(_conn, _cursor, sql, *_args, collected=queries):
            if sql.lstrip().upper().startswith("SELECT"):
                collected.append(sql)

        sa.event.listen(integration_engine.sync_engine, "before_cursor_execute", observe)
        try:
            result = await client.get(
                PATH + "/range", headers=headers, params={"from": DAY, "to": end}
            )
            assert result.status_code == 200
            assert result.json()["days"][0]["unscheduled_items"][0]["task"]["id"] == task["id"]
        finally:
            sa.event.remove(integration_engine.sync_engine, "before_cursor_execute", observe)
        counts.append(len(queries))
    assert counts[0] == counts[1] <= 7


async def test_postgres_habit_projections_weekly_progress_and_archived_sources(
    client, session_factory
):
    owner_id, token = await create_session(client)
    headers = authorization(token)
    h = SimpleNamespace(client=client, owner=SimpleNamespace(headers=headers))
    backlog, morning, early, late = await seed_calendar(h)
    response = await client.get(PATH + "/day", headers=headers, params={"date": DAY})
    assert response.status_code == 200
    day = response.json()
    assert day["scheduled_items"][0]["id"] == morning["id"]
    assert [i["id"] for i in day["unscheduled_items"]] == [early["id"], late["id"]]
    assert day["unplanned_tasks"][0]["id"] == backlog["id"]
    assert len(day["scheduled_habits"]) == 3
    assert len(day["unscheduled_habits"]) == 1
    assert day["flexible_habits"][0]["completed_on_date"]
    assert day["flexible_habits"][0]["completed_this_week"] == 1
    habit_id = day["flexible_habits"][0]["id"]
    assert (await client.delete("/api/v1/habits/" + habit_id, headers=headers)).status_code == 204
    assert (await client.get(PATH + "/day", headers=headers, params={"date": DAY})).json()[
        "flexible_habits"
    ] == []
    async with session_factory() as db:
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(Habit)
                .where(Habit.profile_id == UUID(owner_id))
            )
            == 7
        )
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(HabitCompletion)
                .where(HabitCompletion.profile_id == UUID(owner_id))
            )
            == 2
        )


async def test_replace_planning_postgres_preserves_history_and_replays(client, session_factory):
    owner_id, token = await create_session(client)
    headers = authorization(token)
    _, first = await new_task(client, headers)
    _, second = await new_task(client, headers)
    original = await new_item(
        client, headers, planning_payload(first, start_time="08:35:00", end_time="09:05:00")
    )
    duplicate = await new_item(client, headers, planning_payload(second))
    url = PATH + "/items/" + original["id"] + "/replace"
    payload = planning_payload(
        second,
        start_time="08:35:00",
        end_time="09:05:00",
        expected_updated_at=original["updated_at"],
    )
    rejected = await client.post(url, headers=headers, json=payload)
    assert rejected.status_code == 409
    async with session_factory() as db:
        row = await db.get(AgendaItem, UUID(original["id"]))
        assert row is not None and row.archived_at is None
    archived = await client.delete(PATH + "/items/" + duplicate["id"], headers=headers)
    assert archived.status_code == 204
    result = await client.post(url, headers=headers, json=payload)
    assert result.status_code == 201, result.text
    replacement = result.json()
    replay = await client.post(url, headers=headers, json=payload)
    assert replay.status_code == 200 and replay.json()["id"] == replacement["id"]
    async with session_factory() as db:
        rows = list(
            await db.scalars(sa.select(AgendaItem).where(AgendaItem.profile_id == UUID(owner_id)))
        )
        assert len(rows) == 3
        active = [row for row in rows if row.archived_at is None]
        assert len(active) == 1 and active[0].goal_task_id == UUID(second["id"])
        assert active[0].start_time == time(8, 35)
        assert active[0].end_time == time(9, 5)
        for task_id in (first["id"], second["id"]):
            task = await db.get(GoalTask, UUID(task_id))
            assert task is not None and task.archived_at is None and task.completed_at is None
