import asyncio
from datetime import UTC, datetime
from uuid import uuid4

import pytest
import sqlalchemy as sa

from alembic import command
from app.core.config import settings
from app.core.security import generate_session_token
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)

pytestmark = pytest.mark.integration
PASSWORD = "Una clave privada de 16"


async def test_concurrent_registration_login_replay_and_private_export(client):
    profile, token = await create_session(client)
    headers = authorization(token)
    body = {"email": "persona@example.org", "password": PASSWORD}
    registered = await asyncio.gather(
        *(client.post("/api/v1/auth/register", headers=headers, json=body) for _ in range(2))
    )
    assert [r.status_code for r in registered] == [201, 201]
    assert registered[0].json() == registered[1].json()
    credential = generate_session_token()
    request = {**body, "client_session_token": credential}
    sessions = await asyncio.gather(
        *(client.post("/api/v1/auth/login", json=request) for _ in range(2))
    )
    assert [r.status_code for r in sessions] == [200, 200]
    assert sessions[0].json() == sessions[1].json()
    assert sessions[0].json()["profile_id"] == str(profile)
    data = await client.get("/api/v1/profiles/me/export", headers=authorization(credential))
    assert data.status_code == 200
    assert data.json()["data"]["account"][0]["email"] == body["email"]
    assert "password_hash" not in data.text and PASSWORD not in data.text
    deleted = await client.delete("/api/v1/profiles/me", headers=authorization(credential))
    assert deleted.status_code == 200
    assert (
        await client.post(
            "/api/v1/auth/login", json={**request, "client_session_token": generate_session_token()}
        )
    ).status_code == 401


def test_accounts_migration_preserves_existing_profiles_and_is_reversible(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261112_0022")
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    with database.engine.begin() as db:
        now = datetime.now(UTC)
        db.execute(
            profiles.insert().values(
                id=uuid4(), improvement_areas=[], created_at=now, updated_at=now
            )
        )
    with database.engine.connect() as db:
        before = db.execute(
            sa.text("SELECT id, created_at FROM anonymous_profiles ORDER BY id")
        ).all()
    command.upgrade(database.config, "head")
    command.check(database.config)
    inspector = sa.inspect(database.engine)
    assert "accounts" in inspector.get_table_names()
    assert next(c for c in inspector.get_columns("accounts") if c["name"] == "password_hash")[
        "nullable"
    ]
    with database.engine.connect() as db:
        assert (
            db.scalar(sa.text("SELECT version_num FROM alembic_version"))
            == settings.expected_db_revision
            == "20261206_0027"
        )
        assert (
            db.execute(sa.text("SELECT id, created_at FROM anonymous_profiles ORDER BY id")).all()
            == before
        )
    command.downgrade(database.config, "20261112_0022")
    assert "accounts" not in sa.inspect(database.engine).get_table_names()
    with database.engine.connect() as db:
        assert (
            db.execute(sa.text("SELECT id, created_at FROM anonymous_profiles ORDER BY id")).all()
            == before
        )
    command.upgrade(database.config, "head")
    command.check(database.config)
