"""Focused PostgreSQL persistence and owner-deletion guarantee for BE-S27."""

from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy.exc import IntegrityError

from alembic import command
from app.models import PersonalMessage
from tests.integration.test_agenda import snapshot
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.test_goals import goal_payload
from tests.test_guiding_intentions import payload as intention_payload

pytestmark = pytest.mark.integration


async def test_personal_message_persists_across_sessions_and_cascades_with_profile(
    client, session_factory
):
    profile_id, token = await create_session(client)
    _, other_token = await create_session(client)
    references = []
    for owner_token in (token, other_token):
        goal = await client.post(
            "/api/v1/goals", headers=authorization(owner_token), json=goal_payload()
        )
        intention = await client.post(
            "/api/v1/guiding-intentions",
            headers=authorization(owner_token),
            json=intention_payload(),
        )
        assert goal.status_code == intention.status_code == 201
        references.append({"goal_id": goal.json()["id"], "intention_id": intention.json()["id"]})
    content = "Mi recordatorio personal 🌱\nSin contenido generado."
    created = await client.post(
        "/api/v1/personal-messages",
        headers=authorization(token),
        json={
            "content": content,
            "triggers": ["start", "intention_deviation", "intervention"],
            "active": False,
            **references[0],
        },
    )
    assert created.status_code == 201
    message_id = UUID(created.json()["id"])
    # A fresh database session proves commit/storage rather than an HTTP identity-map echo.
    async with session_factory() as db:
        stored = await db.get(PersonalMessage, message_id)
        assert stored is not None and stored.content == content
        assert stored.profile_id == UUID(profile_id)
        assert stored.triggers == ["start", "intention_deviation", "intervention"]
        assert stored.active is False
        assert stored.goal_id == UUID(references[0]["goal_id"])
        assert stored.intention_id == UUID(references[0]["intention_id"])
    # API checks do not replace database ownership constraints.
    for field, constraint in (
        ("goal_id", "fk_personal_message_owned_goal"),
        ("intention_id", "fk_personal_message_owned_intention"),
    ):
        async with session_factory() as db:
            stored = await db.get(PersonalMessage, message_id)
            setattr(stored, field, UUID(references[1][field]))
            with pytest.raises(IntegrityError) as error:
                await db.commit()
            assert error.value.orig.diag.constraint_name == constraint
            await db.rollback()
    assert (
        await client.delete("/api/v1/profiles/me", headers=authorization(token))
    ).status_code == 200
    async with session_factory() as db:
        assert await db.get(PersonalMessage, message_id) is None


def test_message_options_migration_rejects_truncation_and_preserves_legacy_text(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261102_0013")
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    messages = sa.Table("personal_messages", sa.MetaData(), autoload_with=database.engine)
    owner_id, message_id = uuid4(), uuid4()
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=owner_id, improvement_areas=[]))
        db.execute(messages.insert().values(id=message_id, profile_id=owner_id, content="x" * 121))
    with pytest.raises(RuntimeError, match="exceed 120"):
        command.upgrade(database.config, "head")
    with database.engine.begin() as db:
        assert db.scalar(sa.select(messages.c.content)) == "x" * 121
        db.execute(messages.update().values(content="x" * 120))
        original = tuple(db.execute(sa.select(messages)).one())
    command.upgrade(database.config, "head")
    command.check(database.config)

    # P-01: an upgrade already at head must preserve every table's data and schema.
    tables = sa.inspect(database.engine).get_table_names()
    before_noop = snapshot(database.engine, tables)
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, tables) == before_noop
    options = sa.Table("personal_messages", sa.MetaData(), autoload_with=database.engine)
    with database.engine.connect() as db:
        row = db.execute(sa.select(options)).one()._mapping
        assert row["content"] == "x" * 120 and row["triggers_mask"] == 4
        assert row["active"] is True and row["goal_id"] is None and row["intention_id"] is None
    command.downgrade(database.config, "20261102_0013")
    with database.engine.connect() as db:
        assert tuple(db.execute(sa.select(messages)).one()) == original
    command.upgrade(database.config, "head")
    command.check(database.config)
