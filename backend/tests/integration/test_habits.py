"""BE-S23 PostgreSQL guarantees; executed by CI, never a local PostgreSQL service."""

import asyncio
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from alembic import command
from app.models import AnonymousProfile, GuidingIntention, Habit, HabitCompletion, Intention
from tests.dataset_support import candidate_entities
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.test_habits import habit_payload

pytestmark = pytest.mark.integration
PATH = "/api/v1/habits"
OLD_HEAD = "20261029_0008"
HEAD = "20261207_0031"


async def new_habit(client, token, **changes):
    response = await client.post(PATH, headers=authorization(token), json=habit_payload(**changes))
    assert response.status_code == 201, response.text
    return response.json()


def completion(day=None, **changes):
    return {
        "client_completion_id": str(uuid4()),
        "completed_on": (day or datetime.now(UTC).date()).isoformat(),
        **changes,
    }


async def test_postgres_crud_ownership_history_archive_unmark_and_cascade(client, session_factory):
    owner_id, token = await create_session(client)
    other_id, other_token = await create_session(client)
    item = await new_habit(client, token, frequency_type="specific_days", days_of_week=[1])
    url = f"{PATH}/{item['id']}"
    headers = authorization(token)
    body = completion()
    history_params = {
        "from": body["completed_on"],
        "to": body["completed_on"],
    }
    saved = await client.post(url + "/completions", headers=headers, json=body)
    assert saved.status_code == 201
    assert datetime.fromisoformat(saved.json()["recorded_at"]).utcoffset() == timedelta(0)
    assert (await client.post(url + "/completions", headers=headers, json=body)).status_code == 200
    assert (
        await client.post(url + "/completions", headers=headers, json=completion())
    ).status_code == 409
    for method, suffix in (("GET", ""), ("GET", "/completions"), ("DELETE", "")):
        responses = [
            await client.request(
                method, f"{PATH}/{key}{suffix}", headers=authorization(other_token)
            )
            for key in (item["id"], str(uuid4()))
        ]
        assert [r.status_code for r in responses] == [404, 404]
        assert responses[0].json() == responses[1].json()
    # A composite FK enforces isolation even for a direct writer bypassing HTTP.
    async with session_factory() as db:
        db.add(
            HabitCompletion(
                profile_id=UUID(other_id),
                habit_id=UUID(item["id"]),
                client_completion_id=uuid4(),
                completed_on=datetime.now(UTC).date(),
            )
        )
        with pytest.raises(IntegrityError):
            await db.commit()
        await db.rollback()
    edited = await client.patch(
        url,
        headers=headers,
        json={
            "scheduled_time": "09:00:00",
            "time_zone": "America/Santiago",
            "frequency_type": "times_per_week",
            "days_of_week": None,
            "times_per_week": 2,
        },
    )
    assert edited.status_code == 200
    assert (
        await client.get(url + "/completions", headers=headers, params=history_params)
    ).json() == [saved.json()]
    for _ in range(2):
        result = await client.delete(url, headers=headers)
        assert result.status_code == 204 and not result.content
    assert (await client.get(PATH, headers=headers)).json() == []
    assert (
        await client.get(
            PATH + "/daily-summary", headers=headers, params={"date": body["completed_on"]}
        )
    ).json()["total_habits"] == 0
    assert (
        await client.get(url + "/completions", headers=headers, params=history_params)
    ).json() == [saved.json()]
    assert (
        await client.post(
            url + "/completions",
            headers=headers,
            json=completion(datetime.now(UTC).date() - timedelta(days=1)),
        )
    ).status_code == 409
    for _ in range(2):
        assert (
            await client.delete(url + "/completions/" + body["completed_on"], headers=headers)
        ).status_code == 204
    assert (
        await client.get(url + "/completions", headers=headers, params=history_params)
    ).json() == []
    # Another completed habit survives archiving but is removed with the owner.
    second = await new_habit(client, token)
    await client.post(f"{PATH}/{second['id']}/completions", headers=headers, json=completion())
    assert (await client.delete("/api/v1/profiles/me", headers=headers)).status_code == 200
    async with session_factory() as db:
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(Habit)
                .where(Habit.profile_id == UUID(owner_id))
            )
            == 0
        )
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(HabitCompletion)
                .where(HabitCompletion.profile_id == UUID(owner_id))
            )
            == 0
        )
        assert await db.get(AnonymousProfile, UUID(other_id)) is not None


@pytest.mark.parametrize(
    "scenario",
    [
        "create_replay",
        "create_conflict",
        "complete_replay",
        "complete_same_date",
        "complete_uuid_other_habit",
    ],
)
async def test_concurrency_locks_idempotency_and_unique_constraints(
    client, session_factory, integration_engine, scenario
):
    owner_id, token = await create_session(client)
    headers = authorization(token)
    if scenario.startswith("create"):
        body = habit_payload()
        pairs = [
            (PATH, body),
            (PATH, dict(body) if scenario == "create_replay" else {**body, "is_active": False}),
        ]
    else:
        item = await new_habit(client, token)
        url = f"{PATH}/{item['id']}/completions"
        body = completion()
        next_url, next_body = url, dict(body)
        if scenario == "complete_same_date":
            next_body = completion()
        if scenario == "complete_uuid_other_habit":
            other = await new_habit(client, token)
            next_url = f"{PATH}/{other['id']}/completions"
        pairs = [(url, body), (next_url, next_body)]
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
                asyncio.create_task(client.post(url, headers=headers, json=body))
                for url, body in pairs
            ]
            await asyncio.wait_for(event.wait(), 10)
            assert all(not task.done() for task in tasks)
            await locker.commit()
            responses = await asyncio.wait_for(asyncio.gather(*tasks), 10)
        finally:
            sa.event.remove(integration_engine.sync_engine, "before_cursor_execute", observe)
            await locker.rollback()
            for task in tasks:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
    assert sorted(r.status_code for r in responses) == (
        [200, 201] if scenario.endswith("replay") else [201, 409]
    )
    async with session_factory() as db:
        model = Habit if scenario.startswith("create") else HabitCompletion
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(model)
                .where(model.profile_id == UUID(owner_id))
            )
            == 1
        )


async def test_postgres_summary_week_and_off_schedule_day(client):
    _, token = await create_session(client)
    headers = authorization(token)
    item = await new_habit(client, token, frequency_type="specific_days", days_of_week=[1])
    for day in ("2020-12-27", "2020-12-29", "2021-01-03", "2021-01-04"):
        result = await client.post(
            f"{PATH}/{item['id']}/completions",
            headers=headers,
            json=completion(datetime.fromisoformat(day).date()),
        )
        assert result.status_code == 201
    result = await client.get(
        PATH + "/daily-summary", headers=headers, params={"date": "2020-12-28"}
    )
    row = result.json()["scheduled_habits"][0]
    assert row["completed_this_week"] == 2
    assert row["target_this_week"] == 1
    assert not row["completed_on_date"]
    assert result.json()["completion_percentage"] == 0


def snapshot(engine, tables):
    data = {}
    with engine.connect() as db:
        for name in tables:
            table = sa.Table(name, sa.MetaData(), autoload_with=engine)
            columns = [
                c
                for c in table.c
                if not (name == "usage_metrics" and c.name == "coverage_complete")
                and not (name == "habits" and c.name in {"category", "cleared_content_mask"})
                and not (name == "consent_events" and c.name == "client_event_id")
                and not (name == "personal_messages" and c.name == "client_message_id")
            ]
            if name == "anonymous_profiles" and "display_name" not in table.c:
                columns.append(sa.null().label("display_name"))
            if name == "accounts" and "google_sub" not in table.c:
                columns.append(sa.null().label("google_sub"))
            data[name] = sorted(repr(tuple(row)) for row in db.execute(sa.select(*columns)))
    return data


def test_migration_upgrade_0008_preserves_all_previous_tables_downgrade_reupgrade(
    migration_database,
):
    database = migration_database
    command.upgrade(database.config, OLD_HEAD)
    e = candidate_entities()
    now = datetime.now(UTC)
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
        db.add(
            Intention(
                profile_id=e.profile.id,
                category="study",
                category_taxonomy_version="categories-provisional-v1",
                starts_at=now,
                ends_at=now + timedelta(minutes=30),
            )
        )
        db.add(
            GuidingIntention(
                profile_id=e.profile.id,
                client_guiding_intention_id=uuid4(),
                area="rest",
                statement_kind="custom_local",
                suggestion_frequency="calm",
                started_at=now,
            )
        )
        db.commit()
    previous = [t for t in sa.inspect(database.engine).get_table_names() if t != "alembic_version"]
    before = snapshot(database.engine, previous)
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, previous) == before
    # Constraints, including SQL NULL semantics, must hold for direct writers.
    metadata = sa.MetaData()
    table = sa.Table("habits", metadata, autoload_with=database.engine)
    data = dict(
        id=uuid4(),
        client_habit_id=uuid4(),
        profile_id=e.profile.id,
        creation_fingerprint="0" * 64,
        label_kind="custom_local",
        label_key=None,
        frequency_type="daily",
        weekdays_mask=0,
        times_per_week=None,
        time_zone="UTC",
        is_active=True,
    )
    with database.engine.begin() as db:
        db.execute(table.insert().values(**data))
    for changes in (
        {"frequency_type": "times_per_week", "times_per_week": None},
        {"frequency_type": "specific_days", "weekdays_mask": 0},
        {"frequency_type": "daily", "weekdays_mask": 1},
        {"label_kind": "preset", "label_key": None},
        {"archived_at": now, "is_active": True},
    ):
        with pytest.raises(IntegrityError), database.engine.begin() as db:
            db.execute(table.update().values(**changes))
    with pytest.raises(IntegrityError), database.engine.begin() as db:
        db.execute(table.insert().values(**{**data, "id": uuid4()}))
    command.downgrade(database.config, OLD_HEAD)
    assert not {"habits", "habit_completions"} & set(sa.inspect(database.engine).get_table_names())
    assert snapshot(database.engine, previous) == before
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, previous) == before


def test_empty_installation_current_and_alembic_check(migration_database):
    command.upgrade(migration_database.config, "head")
    command.check(migration_database.config)
    with migration_database.engine.connect() as db:
        assert db.scalar(sa.text("SELECT version_num FROM alembic_version")) == HEAD
