"""BE-10 migration and lock ordering against guarded disposable PostgreSQL 16."""

import asyncio
from contextvars import ContextVar
from datetime import UTC, datetime, time, timedelta
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from alembic.script import ScriptDirectory
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker
from sqlalchemy.orm import Session

from alembic import command
from app.core.config import settings
from app.db.session import get_db
from app.main import app
from app.models import (
    AnonymousProfile,
    GuidingIntention,
    Intervention,
    InterventionPreference,
)
from tests.dataset_support import candidate_entities
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.integration.test_old_metrics import metric_payload
from tests.integration.test_old_metrics import owned_context as owned_context

pytestmark = pytest.mark.integration
PATH = "/api/v1/profiles/me/intervention-preferences"
HEAD = "20261207_0030"
PREVIOUS = "20261206_0027"


def test_historical_transition_preserves_data_and_documents_lossy_roundtrip(migration_database):
    database = migration_database
    command.upgrade(database.config, PREVIOUS)
    assert ScriptDirectory.from_config(database.config).get_heads() == [HEAD]
    originals = [0, 1, 2, 3, 4, 5, 6, 8, 20]
    owners = [uuid4() for _ in originals]
    now = datetime.now(UTC)
    with Session(database.engine) as db:
        for owner, limit in zip(owners, originals, strict=True):
            profile = AnonymousProfile(id=owner, improvement_areas=["rest"])
            db.add(profile)
            db.flush()
            e = candidate_entities(profile=profile)
            db.add_all([e.metric, *e.consents])
            db.flush()
            db.add(e.intervention)
            db.add(
                GuidingIntention(
                    profile_id=owner,
                    client_guiding_intention_id=uuid4(),
                    area="rest",
                    statement_kind="custom_local",
                    suggestion_frequency="calm",  # Deliberately differs from numeric choice.
                    started_at=now - timedelta(days=1),
                )
            )
            db.add(
                InterventionPreference(
                    profile_id=owner,
                    max_per_24_hours=limit,
                    suggestions_enabled=False,
                    intention_deviation_enabled=False,
                    support_style="disabled",
                    notifications_enabled=True,
                    paused_until=now + timedelta(days=1),
                    quiet_start=time(22),
                    quiet_end=time(8),
                    time_zone="America/Santiago",
                    recreational_daily_limit_seconds=888,
                    rest_start=time(23),
                    rest_end=time(7),
                    rest_minimum_usage_seconds=345,
                    general_rules_valid_from=now - timedelta(days=2),
                    updated_at=now,
                )
            )
        db.commit()

    historical_schema = sa.MetaData()
    historical_schema.reflect(bind=database.engine)

    def snapshot():
        with database.engine.connect() as db:
            return {
                table.name: [dict(row) for row in db.execute(sa.select(table)).mappings()]
                for table in historical_schema.sorted_tables
                if table.name != "alembic_version"
            }

    before = snapshot()
    expected = {6: 4, 4: 2}
    command.upgrade(database.config, "head")
    command.check(database.config)
    after = snapshot()
    before_prefs = {row["profile_id"]: row for row in before.pop("intervention_preferences")}
    after_prefs = {row["profile_id"]: row for row in after.pop("intervention_preferences")}
    assert after == before  # Includes intentions, evidence, interventions and consent history.
    for owner, limit in zip(owners, originals, strict=True):
        assert after_prefs[owner] == {
            **before_prefs[owner],
            "max_per_24_hours": expected.get(limit, limit),
        }
    # Staying at head is safe: a repeated upgrade does not apply the conversion twice.
    first_upgrade = snapshot()
    command.upgrade(database.config, "head")
    assert snapshot() == first_upgrade
    command.downgrade(database.config, PREVIOUS)
    assert snapshot() == first_upgrade  # No invented inverse or automatic increase.
    command.upgrade(database.config, "head")
    command.check(database.config)
    repeated = snapshot()
    for row in repeated.pop("intervention_preferences"):
        previous = after_prefs[row["profile_id"]]
        assert row == {
            **previous,
            "max_per_24_hours": expected.get(
                previous["max_per_24_hours"], previous["max_per_24_hours"]
            ),
        }
    assert repeated == before
    with database.engine.connect() as db:
        assert db.scalar(sa.text("SELECT version_num FROM alembic_version")) == HEAD
        assert 160000 <= int(db.scalar(sa.text("SHOW server_version_num"))) < 170000
    assert settings.expected_db_revision == HEAD


@pytest.mark.parametrize("method", ["PUT", "PATCH"])
async def test_default_and_legacy_client_preserve_persisted_controls(
    client, session_factory, method
):
    owner, token = await create_session(client)
    headers = authorization(token)
    assert (await client.get(PATH, headers=headers)).json()["max_per_24_hours"] == 2
    before = await client.patch(
        PATH,
        headers=headers,
        json={
            "suggestions_enabled": False,
            "intention_deviation_enabled": False,
            "notifications_enabled": True,
            "support_style": "reflective",
            "time_zone": "America/Santiago",
            "quiet_start": "22:00:00",
            "quiet_end": "08:00:00",
            "paused_until": (datetime.now(UTC) + timedelta(hours=1)).isoformat(),
            "recreational_daily_limit_seconds": 777,
            "rest_start": "23:00:00",
            "rest_end": "07:00:00",
            "rest_minimum_usage_seconds": 345,
        },
    )
    assert before.status_code == 200
    consents = (await client.get("/api/v1/privacy/consents", headers=headers)).json()
    for requested, effective in ((6, 4), (4, 4), (2, 2), (1, 1), (0, 0)):
        result = await client.request(
            method, PATH, headers=headers, json={"max_per_24_hours": requested}
        )
        assert result.status_code == 200, result.text
        assert result.json() == {
            **before.json(),
            "max_per_24_hours": effective,
            "updated_at": result.json()["updated_at"],
        }
        async with session_factory() as db:
            assert (await db.get(InterventionPreference, UUID(owner))).max_per_24_hours == effective
    assert (await client.get("/api/v1/privacy/consents", headers=headers)).json() == consents


@pytest.mark.parametrize("first", ["preference", "generation"])
async def test_frequency_reduction_serializes_with_generation(
    client, owned_context, session_factory, integration_engine, monkeypatch, first
):
    h = owned_context
    headers = authorization(h.token)

    def body(offset):
        end = h.now - timedelta(minutes=offset)
        return metric_payload(
            end,
            intention_id=h.intention_id,
            window_start=(end - timedelta(minutes=5)).isoformat(),
            observed_duration_seconds=300,
        )

    initial = await client.post("/api/v1/usage-metrics", headers=headers, json=body(10))
    assert initial.status_code == 201 and initial.json()["intervention"]
    acquired = asyncio.Event()
    second_requested = asyncio.Event()
    operation = ContextVar("frequency_test_operation", default="")

    class OrderedSession(AsyncSession):
        async def scalar(self, statement, *args, **kwargs):
            sql = str(statement)
            locking = "anonymous_profiles.id" in sql and "FOR UPDATE" in sql
            leader = operation.get() == first
            if locking and not leader:
                second_requested.set()
            result = await super().scalar(statement, *args, **kwargs)
            if locking and leader:
                acquired.set()
                await asyncio.wait_for(second_requested.wait(), 5)
            return result

    factory = async_sessionmaker(integration_engine, class_=OrderedSession, expire_on_commit=False)

    async def get_ordered_db():
        async with factory() as db:
            yield db

    async def preference():
        operation.set("preference")
        return await client.patch(PATH, headers=headers, json={"max_per_24_hours": 1})

    async def generation():
        operation.set("generation")
        return await client.post("/api/v1/usage-metrics", headers=headers, json=body(5))

    tasks = []
    monkeypatch.setitem(app.dependency_overrides, get_db, get_ordered_db)
    try:
        operations = {"preference": preference, "generation": generation}
        tasks.append(asyncio.create_task(operations[first](), name=first))
        await asyncio.wait_for(acquired.wait(), 5)
        other = "generation" if first == "preference" else "preference"
        tasks.append(asyncio.create_task(operations[other](), name=other))
        results = await asyncio.wait_for(asyncio.gather(*tasks), 15)
        assert sorted(r.status_code for r in results) == [200, 201]
    finally:
        for task in tasks:
            if not task.done():
                task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)
        monkeypatch.delitem(app.dependency_overrides, get_db)
    later = await client.post("/api/v1/usage-metrics", headers=headers, json=body(0))
    assert later.status_code == 201 and later.json()["intervention"] is None
    async with session_factory() as db:
        count = await db.scalar(
            sa.select(sa.func.count())
            .select_from(Intervention)
            .where(Intervention.profile_id == h.profile_id)
        )
        assert count == (1 if first == "preference" else 2)
        assert (await db.get(InterventionPreference, h.profile_id)).max_per_24_hours == 1
