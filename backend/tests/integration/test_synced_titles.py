import asyncio
import hashlib
import json
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa

from alembic import command
from app.core.security import generate_session_token
from app.models import Goal, Habit
from app.services.agenda_planning import PlanningContext
from tests.integration.test_accounts import PASSWORD
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.integration.test_legacy_category_migration import reflect
from tests.test_goals import goal_payload, task_payload
from tests.test_google_accounts import google_body, mock_google
from tests.test_habits import habit_payload

pytestmark = pytest.mark.integration
GOALS = "/api/v1/goals"
HABITS = "/api/v1/habits"
CASES = [
    (GOALS, Goal, "client_goal_id", goal_payload, {"is_completed": True}),
    (HABITS, Habit, "client_habit_id", habit_payload, {"scheduled_time": "09:00:00"}),
]


async def register(client, headers):
    credentials = {"email": f"{uuid4()}@example.org", "password": PASSWORD}
    response = await client.post("/api/v1/auth/register", headers=headers, json=credentials)
    assert response.status_code == 201, response.text
    return credentials


async def login(client, credentials, profile_id):
    token = generate_session_token()
    response = await client.post(
        "/api/v1/auth/login", json={**credentials, "client_session_token": token}
    )
    assert response.status_code == 200, response.text
    assert response.json()["profile_id"] == profile_id
    return authorization(token)


@pytest.mark.parametrize("path,model,client_key,payload,config_patch", CASES)
async def test_registered_title_lifecycle_and_profile_isolation(
    client, session_factory, caplog, path, model, client_key, payload, config_patch
):
    profile_id, token = await create_session(client)
    owner = authorization(token)
    credentials = await register(client, owner)
    device = await login(client, credentials, profile_id)
    _, other_token = await create_session(client)
    other = authorization(other_token)
    await register(client, other)

    title = "  Mañana, más allá 🌱  "
    body = payload(title=title)
    created = await client.post(path, headers=owner, json=body)
    assert created.status_code == 201, created.text
    row = created.json()
    detail = f"{path}/{row['id']}"
    assert row["title"] == title
    assert row["label_key"] == body["label_key"]
    assert (await client.get(detail, headers=device)).json() == row
    assert (await client.get(path, headers=device)).json() == [row]
    assert (await client.get(path, headers=other)).json() == []
    assert (await client.get(detail, headers=other)).status_code == 404
    assert (
        await client.patch(detail, headers=other, json={"title_if_missing": "Ajeno"})
    ).status_code == 404
    copy = await client.post(path, headers=other, json={**body, "title": "Otra cuenta"})
    assert copy.status_code == 201 and copy.json()["id"] != row["id"]
    assert copy.json()[client_key] == row[client_key]

    assert (await client.patch(detail, headers=device, json={"title": "Cambio"})).status_code == 409
    baseline = {"If-Match": f'"{row["updated_at"]}"'}
    edits = await asyncio.gather(
        client.patch(detail, headers={**device, **baseline}, json={"title": "Edición A"}),
        client.patch(detail, headers={**owner, **baseline}, json={"title": "Edición B"}),
    )
    assert sorted(response.status_code for response in edits) == [200, 409]
    renamed = next(response.json() for response in edits if response.status_code == 200)
    assert renamed["title"] in {"Edición A", "Edición B"}
    assert (await client.patch(detail, headers=owner, json={"title": None})).json() == renamed
    changed = await client.patch(detail, headers=owner, json=config_patch)
    assert changed.status_code == 200 and changed.json()["title"] == renamed["title"]
    replay = await client.post(path, headers=device, json=body)
    assert replay.status_code == 200 and replay.json() == changed.json()
    different = await client.post(path, headers=device, json={**body, "title": "Otro título"})
    assert different.status_code == 409

    if path == HABITS:
        summary = await client.get(path + "/daily-summary?date=2026-01-01", headers=device)
        assert summary.json()["scheduled_habits"][0]["title"] == renamed["title"]
        agenda = await client.get("/api/v1/agenda/day?date=2026-01-01", headers=device)
        assert agenda.json()["scheduled_habits"][0]["title"] == renamed["title"]
        async with session_factory() as db:
            habit = await db.get(Habit, UUID(row["id"]))
            snapshot = PlanningContext([], [habit], []).snapshot()
            assert "title" not in snapshot["habits"][0]
    assert (await client.delete(detail, headers=owner)).status_code == 204
    archived = (await client.get(detail, headers=device)).json()
    assert archived["archived_at"] and archived["title"] == renamed["title"]
    assert (await client.get(path, headers=device)).json() == []
    assert (
        await client.patch(detail, headers=device, json={"title_if_missing": "Caché"})
    ).status_code == 409
    exported = (await client.get("/api/v1/profiles/me/export", headers=device)).json()
    assert exported["data"][path.split("/")[-1]][0]["title"] == renamed["title"]

    assert (await client.delete("/api/v1/sessions/me", headers=owner)).status_code == 204
    assert (await client.get(detail, headers=owner)).status_code == 401
    revoked = await client.patch(
        detail, headers=owner, json={"title_if_missing": "Sesión revocada"}
    )
    assert revoked.status_code == 401
    assert (await client.delete("/api/v1/profiles/me", headers=device)).status_code == 200
    async with session_factory() as db:
        assert await db.get(model, UUID(row["id"])) is None
        assert (await db.get(model, UUID(copy.json()["id"]))).title == "Otra cuenta"
    assert title not in caplog.text
    assert renamed["title"] not in caplog.text


@pytest.mark.parametrize("path,model,client_key,payload,_config_patch", CASES)
async def test_anonymous_registration_and_atomic_historical_fill(
    client, session_factory, caplog, path, model, client_key, payload, _config_patch
):
    profile_id, token = await create_session(client)
    owner = authorization(token)
    body = payload(label_kind="custom_local", label_key=None)
    private_title = "Texto privado de este perfil"
    forbidden = await client.post(path, headers=owner, json={**body, "title": private_title})
    assert forbidden.status_code == 403 and private_title not in forbidden.text
    assert (await client.get(path, headers=owner)).json() == []
    created = await client.post(path, headers=owner, json=body)
    assert created.status_code == 201, created.text
    row = created.json()
    detail = f"{path}/{row['id']}"
    assert row["title"] is None
    for field in ("title", "title_if_missing"):
        response = await client.patch(
            detail,
            headers={**owner, "If-Match": row["updated_at"]},
            json={field: private_title},
        )
        assert response.status_code == 403 and private_title not in response.text

    legacy = {key: value for key, value in body.items() if key != client_key}
    if model is Habit:
        legacy.update(days_of_week=None, times_per_week=None, scheduled_time=None, is_active=True)
    digest = hashlib.sha256(
        json.dumps(legacy, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()
    async with session_factory() as db:
        stored = await db.get(model, UUID(row["id"]))
        assert stored.title is None and stored.creation_fingerprint == digest

    credentials = await register(client, owner)
    device = await login(client, credentials, profile_id)
    fills = await asyncio.gather(
        client.patch(detail, headers=device, json={"title_if_missing": "Caché A"}),
        client.patch(detail, headers=owner, json={"title_if_missing": "Caché B"}),
    )
    assert [response.status_code for response in fills] == [200, 200]
    filled = fills[0].json()
    assert filled == fills[1].json()
    assert filled["title"] in {"Caché A", "Caché B"}
    assert filled["id"] == row["id"]
    assert (await client.get(path, headers=device)).json() == [filled]
    edited = await client.patch(
        detail, headers={**device, "If-Match": filled["updated_at"]}, json={"title": "Edición"}
    )
    assert edited.status_code == 200, edited.text
    late = await client.patch(detail, headers=owner, json={"title_if_missing": "Caché antigua"})
    assert late.json() == edited.json()
    for old_body in (body, {**body, "title": None}):
        replay = await client.post(path, headers=device, json=old_body)
        assert replay.status_code == 200 and replay.json() == edited.json()
    async with session_factory() as db:
        stored = await db.get(model, UUID(row["id"]))
        assert stored.creation_fingerprint == digest
    assert private_title not in caplog.text


async def test_google_link_preserves_goal_and_habit_ids(client, monkeypatch):
    profile_id, token = await create_session(client)
    owner = authorization(token)
    goal = (await client.post(GOALS, headers=owner, json=goal_payload())).json()
    habit = (
        await client.post(HABITS, headers=owner, json=habit_payload(goal_id=goal["id"]))
    ).json()
    mock_google(monkeypatch)
    request = google_body()
    linked = await client.post("/api/v1/auth/google", headers=owner, json=request)
    assert linked.status_code == 200 and linked.json()["profile_id"] == profile_id
    another = google_body()
    logged_in = await client.post("/api/v1/auth/google", json=another)
    assert logged_in.status_code == 200 and logged_in.json()["profile_id"] == profile_id
    for path, row in ((GOALS, goal), (HABITS, habit)):
        detail = f"{path}/{row['id']}"
        title = f"Mi título {path}"
        response = await client.patch(detail, headers=owner, json={"title_if_missing": title})
        assert response.status_code == 200 and response.json()["title"] == title
        reader = authorization(another["client_session_token"])
        server = await client.get(detail, headers=reader)
        assert server.json() == response.json()
    assert server.json()["goal_id"] == goal["id"]
    _, other_token = await create_session(client)
    other = authorization(other_token)
    conflict = await client.post("/api/v1/auth/google", headers=other, json=google_body())
    assert conflict.status_code == 409
    assert (await client.get(GOALS, headers=other)).json() == []
    assert (await client.get(HABITS, headers=other)).json() == []
    assert (await client.delete("/api/v1/profiles/me", headers=owner)).status_code == 200


@pytest.mark.parametrize("path,payload", [(GOALS, goal_payload), (HABITS, habit_payload)])
async def test_title_validation_and_error_redaction(client, caplog, path, payload):
    _, token = await create_session(client)
    owner = authorization(token)
    await register(client, owner)
    marker = "TÍTULO PRIVADO DE PRUEBA"
    created = await client.post(path, headers=owner, json=payload(title="ñ" * 200))
    assert created.status_code == 201, created.text
    row = created.json()
    detail = f"{path}/{row['id']}"
    for invalid in (12, True, {"text": marker}, "", "\t\u2003", marker * 201, marker + "\0"):
        rejected = await client.post(path, headers=owner, json=payload(title=invalid))
        edit = await client.patch(
            detail, headers={**owner, "If-Match": row["updated_at"]}, json={"title": invalid}
        )
        for response in (rejected, edit):
            assert response.status_code == 422
            assert marker not in response.text
    for body in (
        {"title_if_missing": None},
        {"title_if_missing": marker, "title": marker},
        {
            "title_if_missing": marker,
            **({"is_completed": True} if path == GOALS else {"is_active": False}),
        },
    ):
        assert (await client.patch(detail, headers=owner, json=body)).status_code == 422
    if path == GOALS:
        rejected = await client.post(
            detail + "/tasks", headers=owner, json=task_payload(title=marker + "\0")
        )
        assert rejected.status_code == 422 and marker not in rejected.text
    assert (await client.get(detail, headers=owner)).json() == row
    assert marker not in caplog.text


def test_title_migration_preserves_rows_and_downgrade_discards_only_titles(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261207_0029")
    profiles, goals, habits = (
        reflect(database.engine, name) for name in ("anonymous_profiles", "goals", "habits")
    )
    profile_id, goal_id, habit_id = uuid4(), uuid4(), uuid4()
    label = {"label_kind": "custom_local", "creation_fingerprint": "0" * 64}
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=profile_id, improvement_areas=[]))
        db.execute(
            goals.insert().values(
                id=goal_id, profile_id=profile_id, client_goal_id=uuid4(), **label
            )
        )
        db.execute(
            habits.insert().values(
                id=habit_id,
                profile_id=profile_id,
                goal_id=goal_id,
                client_habit_id=uuid4(),
                frequency_type="daily",
                weekdays_mask=0,
                is_active=True,
                time_zone="UTC",
                **label,
            )
        )
        before = [db.execute(sa.select(table)).one() for table in (goals, habits)]

    command.upgrade(database.config, "head")
    command.check(database.config)
    with database.engine.begin() as db:
        for table, original in zip((goals, habits), before, strict=True):
            after = reflect(database.engine, table.name)
            original_columns = [after.c[column.name] for column in table.c]
            assert db.execute(sa.select(*original_columns, after.c.title)).one() == (
                *original,
                None,
            )
            db.execute(after.update().values(title="Mañana"))

    command.downgrade(database.config, "20261207_0029")
    assert "title" not in reflect(database.engine, "goals").c
    assert "title" not in reflect(database.engine, "habits").c
    command.upgrade(database.config, "head")
    command.check(database.config)
    with database.engine.connect() as db:
        for table, original in zip((goals, habits), before, strict=True):
            after = reflect(database.engine, table.name)
            original_columns = [after.c[column.name] for column in table.c]
            assert db.execute(sa.select(*original_columns, after.c.title)).one() == (
                *original,
                None,
            )
