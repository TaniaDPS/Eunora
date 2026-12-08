import asyncio
from uuid import uuid4

import pytest
import sqlalchemy as sa

from alembic import command
from app.core.config import settings
from tests.integration.test_agenda import snapshot
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)

pytestmark = pytest.mark.integration


async def test_message_creation_replay_is_owned_exact_and_does_not_duplicate(client):
    _, token = await create_session(client)
    _, other = await create_session(client)
    headers = authorization(token)
    body = {
        "client_message_id": str(uuid4()),
        "content": "Recordatorio personal",
        "triggers": ["start"],
    }
    rows = await asyncio.gather(
        *(client.post("/api/v1/personal-messages", headers=headers, json=body) for _ in range(2))
    )
    assert [r.status_code for r in rows] == [201, 201]
    assert rows[0].json() == rows[1].json()
    path = "/api/v1/personal-messages/" + rows[0].json()["id"]
    assert (
        await client.post(
            "/api/v1/personal-messages", headers=headers, json={**body, "content": "Changed"}
        )
    ).status_code == 409
    edited = await client.patch(path, headers=headers, json={"active": False})
    replayed = await client.post("/api/v1/personal-messages", headers=headers, json=body)
    assert replayed.json()["active"] is False and replayed.json()["id"] == edited.json()["id"]
    assert len((await client.get("/api/v1/personal-messages", headers=headers)).json()) == 1
    second = await client.post("/api/v1/personal-messages", headers=authorization(other), json=body)
    assert second.status_code == 201 and second.json()["id"] != rows[0].json()["id"]
    assert (await client.delete(path, headers=headers)).status_code == 204
    assert (
        await client.post("/api/v1/personal-messages", headers=headers, json=body)
    ).status_code == 409
    assert (await client.get("/api/v1/personal-messages", headers=headers)).json() == []


async def test_old_consent_replay_after_revocation_never_regrants(client):
    _, token = await create_session(client)
    headers = authorization(token)
    body = {
        "client_event_id": str(uuid4()),
        "consent_type": "usage_metrics_processing",
        "action": "granted",
        "notice_version": settings.usage_metrics_notice_version,
    }
    responses = await asyncio.gather(
        *(
            client.post("/api/v1/privacy/consent-events", headers=headers, json=body)
            for _ in range(2)
        )
    )
    assert [r.status_code for r in responses] == [201, 201]
    assert responses[0].json() == responses[1].json()
    assert (
        await client.post(
            "/api/v1/privacy/consent-events", headers=headers, json={**body, "action": "revoked"}
        )
    ).status_code == 409
    revoke = {**body, "client_event_id": str(uuid4()), "action": "revoked"}
    assert (
        await client.post("/api/v1/privacy/consent-events", headers=headers, json=revoke)
    ).status_code == 201
    assert (
        await client.post("/api/v1/privacy/consent-events", headers=headers, json=body)
    ).json() == responses[0].json()
    state = (await client.get("/api/v1/privacy/consents", headers=headers)).json()
    assert (
        next(row for row in state if row["consent_type"] == "usage_metrics_processing")["is_active"]
        is False
    )
    assert (
        len((await client.get("/api/v1/privacy/consent-events", headers=headers)).json()) == 3
    )  # privacy + grant + revoke


async def test_message_if_match_prevents_delayed_edits_and_delete_from_overwriting(client):
    _, token = await create_session(client)
    headers = authorization(token)
    body = {"content": "Original", "triggers": ["start"]}
    created = await client.post("/api/v1/personal-messages", headers=headers, json=body)
    path = "/api/v1/personal-messages/" + created.json()["id"]
    version = created.json()["updated_at"]
    edited = await client.patch(
        path, headers={**headers, "If-Match": f'"{version}"'}, json={"content": "New"}
    )
    assert edited.status_code == 200
    assert (
        await client.patch(
            path, headers={**headers, "If-Match": version}, json={"content": "Stale"}
        )
    ).status_code == 409
    assert (await client.delete(path, headers={**headers, "If-Match": version})).status_code == 409
    assert (await client.get(path, headers=headers)).json()["content"] == "New"
    assert (
        await client.delete(path, headers={**headers, "If-Match": edited.json()["updated_at"]})
    ).status_code == 204
    # A missing row remains 404: no blanket "already deleted" success.
    assert (await client.delete(path, headers=headers)).status_code == 404


@pytest.mark.parametrize("value", ["*", "invalid", "2026-11-01T00:00:00"])
async def test_if_match_requires_aware_timestamp(client, value):
    _, token = await create_session(client)
    response = await client.patch(
        "/api/v1/goals/" + str(uuid4()),
        headers={**authorization(token), "If-Match": value},
        json={"is_completed": True},
    )
    assert response.status_code == 422


def test_nullable_replay_migration_preserves_legacy_rows(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261110_0020")
    names = [n for n in sa.inspect(database.engine).get_table_names() if n != "alembic_version"]
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    messages = sa.Table("personal_messages", sa.MetaData(), autoload_with=database.engine)
    owner = uuid4()
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=owner, improvement_areas=[]))
        db.execute(
            messages.insert().values(
                id=uuid4(), profile_id=owner, content="Legacy", triggers_mask=1
            )
        )
    before = snapshot(database.engine, names)
    command.upgrade(database.config, "head")
    command.check(database.config)
    with database.engine.connect() as db:
        assert db.scalar(sa.text("SELECT client_message_id FROM personal_messages")) is None
        assert (
            db.scalar(sa.text("SELECT version_num FROM alembic_version"))
            == settings.expected_db_revision
            == "20261207_0031"
        )
    command.downgrade(database.config, "20261110_0020")
    assert snapshot(database.engine, names) == before
    command.upgrade(database.config, "head")
    command.check(database.config)
