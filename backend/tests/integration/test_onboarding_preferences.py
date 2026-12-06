import asyncio
from datetime import UTC, datetime, time, timedelta
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa

from alembic import command
from app.models import InterventionPreference
from tests.integration.test_anonymous_flow import authorization, create_session, set_consent
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.test_guiding_intentions import payload

pytestmark = pytest.mark.integration
PATH = "/api/v1/profiles/me/intervention-preferences"


async def test_concurrent_partial_updates_and_frequency_precedence(client, session_factory):
    profile_id, token = await create_session(client)
    headers = authorization(token)
    saved = await client.patch(
        PATH,
        headers=headers,
        json={
            "time_zone": "America/Santiago",
            "quiet_start": "22:00:00",
            "quiet_end": "08:00:00",
            "paused_until": (datetime.now(UTC) + timedelta(hours=1)).isoformat(),
        },
    )
    assert saved.status_code == 200
    responses = await asyncio.gather(
        client.patch(PATH, headers=headers, json={"suggestions_enabled": False}),
        client.patch(PATH, headers=headers, json={"support_style": "practical"}),
        client.patch(PATH, headers=headers, json={"notifications_enabled": True}),
    )
    assert [r.status_code for r in responses] == [200, 200, 200]
    activation = payload(suggestion_frequency="calm")
    assert (
        await client.post("/api/v1/guiding-intentions", headers=headers, json=activation)
    ).status_code == 201
    await client.patch(PATH, headers=headers, json={"max_per_24_hours": 3})
    replay = await client.post("/api/v1/guiding-intentions", headers=headers, json=activation)
    assert replay.status_code == 200
    async with session_factory() as db:
        row = await db.get(InterventionPreference, UUID(profile_id))
        assert row.suggestions_enabled is False
        assert row.support_style == "practical" and row.notifications_enabled is True
        assert row.max_per_24_hours == 3
        assert row.time_zone == "America/Santiago" and row.quiet_start == time(22)
        assert row.paused_until is not None


async def test_consents_remain_independent_and_versioned(client):
    _, token = await create_session(client)
    headers = authorization(token)

    async def states():
        response = await client.get("/api/v1/privacy/consents", headers=headers)
        return {row["consent_type"]: row for row in response.json()}

    initial = await states()
    assert not initial["usage_metrics_processing"]["is_active"]
    assert not initial["model_training"]["is_active"]
    assert (await set_consent(client, token, "model_training", "granted")).status_code == 201
    assert not (await states())["usage_metrics_processing"]["is_active"]
    assert (
        await set_consent(client, token, "usage_metrics_processing", "granted")
    ).status_code == 201
    await set_consent(client, token, "usage_metrics_processing", "revoked")
    final = await states()
    assert final["model_training"]["is_active"]
    assert not final["usage_metrics_processing"]["is_active"]


def test_migration_preserves_preferences_and_downgrades_cleanly(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261102_0014")
    metadata = sa.MetaData()
    profiles = sa.Table("anonymous_profiles", metadata, autoload_with=database.engine)
    preferences = sa.Table("intervention_preferences", metadata, autoload_with=database.engine)
    owner = uuid4()
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=owner, improvement_areas=["focus"]))
        db.execute(
            preferences.insert().values(
                profile_id=owner,
                time_zone="America/Santiago",
                max_per_24_hours=2,
                quiet_start=time(22),
                quiet_end=time(8),
                updated_at=datetime.now(UTC),
            )
        )
        before = dict(db.execute(sa.select(preferences)).mappings().one())
    command.upgrade(database.config, "head")
    command.check(database.config)
    upgraded = sa.Table("intervention_preferences", sa.MetaData(), autoload_with=database.engine)
    with database.engine.connect() as db:
        row = dict(db.execute(sa.select(upgraded)).mappings().one())
        assert row == {
            **before,
            "suggestions_enabled": True,
            "intention_deviation_enabled": True,
            "support_style": "brief",
            "notifications_enabled": False,
            "recreational_daily_limit_seconds": None,
            "rest_start": None,
            "rest_end": None,
            "rest_minimum_usage_seconds": None,
            "general_rules_valid_from": None,
        }
    command.downgrade(database.config, "20261102_0014")
    with database.engine.connect() as db:
        assert dict(db.execute(sa.select(preferences)).mappings().one()) == before
    command.upgrade(database.config, "head")
    command.check(database.config)
