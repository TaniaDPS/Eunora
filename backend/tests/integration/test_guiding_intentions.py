"""BE-S22: real transactions, partial indexes, cascades and Alembic; CI only."""

import asyncio
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy.exc import IntegrityError

from alembic import command
from app.core.config import settings
from app.domain.enums import GuidingIntentionArea, GuidingStatementKind, SuggestionFrequency
from app.models import AnonymousProfile, GuidingIntention, InterventionPreference, UsageMetric
from app.schemas.mvp import GuidingIntentionCreate
from app.services.guiding_intentions import activate_guiding_intention
from tests.dataset_support import candidate_entities
from tests.integration.test_anonymous_flow import authorization, create_session, set_consent
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.test_guiding_intentions import payload

pytestmark = pytest.mark.integration
PATH = "/api/v1/guiding-intentions"
OLD_HEAD = "20261025_0007"
HEAD = "20261130_0025"


async def test_http_history_replay_preferences_owner_and_profile_deletion(client, session_factory):
    owner_id, token = await create_session(client)
    _, other_token = await create_session(client)
    headers = authorization(token)
    assert (await client.get(PATH + "/current", headers=headers)).status_code == 404
    body = payload(suggestion_frequency="frequent")
    first = await client.post(PATH, headers=headers, json=body)
    assert first.status_code == 201
    first_id = UUID(first.json()["id"])
    async with session_factory() as db:
        pref = await db.get(InterventionPreference, UUID(owner_id))
        assert pref.max_per_24_hours == 6
        pref.time_zone = "America/Santiago"
        pref.quiet_start = datetime.strptime("22:00", "%H:%M").time()
        pref.quiet_end = datetime.strptime("08:00", "%H:%M").time()
        pref.paused_until = datetime.now(UTC) + timedelta(days=1)
        await db.commit()
        preserved = (pref.time_zone, pref.quiet_start, pref.quiet_end, pref.paused_until)
    second = await client.post(PATH, headers=headers, json=payload(suggestion_frequency="calm"))
    assert second.status_code == 201
    second_id = UUID(second.json()["id"])
    async with session_factory() as db:
        first_row = await db.get(GuidingIntention, first_id)
        second_row = await db.get(GuidingIntention, second_id)
        assert first_row.ended_at == second_row.started_at
        assert first_row.started_at < first_row.ended_at
        assert second_row.started_at.utcoffset() == timedelta(0)
        pref = await db.get(InterventionPreference, UUID(owner_id))
        assert pref.max_per_24_hours == 1
        assert (pref.time_zone, pref.quiet_start, pref.quiet_end, pref.paused_until) == preserved
        pref.max_per_24_hours = 8
        await db.commit()
    replay = await client.post(PATH, headers=headers, json=body)
    assert replay.status_code == 200
    assert replay.json()["ended_at"] is not None
    assert (await client.get(PATH + "/current", headers=headers)).json()["id"] == str(second_id)
    conflict = await client.post(PATH, headers=headers, json={**body, "area": "other"})
    assert conflict.status_code == 409
    history = await client.get(PATH, headers=headers, params={"limit": 1, "offset": 1})
    assert history.status_code == 200
    assert history.json()[0]["id"] == str(first_id)
    assert history.headers["X-Total-Count"] == "2"
    assert history.headers["X-Limit"] == history.headers["X-Offset"] == "1"
    assert (
        await client.get(PATH + "/current", headers=authorization(other_token))
    ).status_code == 404
    assert (await client.get(PATH, headers=authorization(other_token))).json() == []
    async with session_factory() as db:
        assert (await db.get(InterventionPreference, UUID(owner_id))).max_per_24_hours == 8
    assert (await client.delete("/api/v1/profiles/me", headers=headers)).status_code == 200
    async with session_factory() as db:
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(GuidingIntention)
                .where(GuidingIntention.profile_id == UUID(owner_id))
            )
            == 0
        )


@pytest.mark.parametrize("identical", [False, True])
async def test_concurrent_activations_wait_for_profile_and_leave_one_current(
    client, session_factory, integration_engine, identical
):
    owner_id, token = await create_session(client)
    owner_id = UUID(owner_id)
    body = payload()
    next_body = dict(body) if identical else payload(suggestion_frequency="calm")
    reached_lock = asyncio.Event()
    attempted = 0

    def before_execute(_conn, _cursor, statement, _params, _context, _many):
        nonlocal attempted
        if "FOR UPDATE" in statement and "anonymous_profiles.id" in statement:
            attempted += 1
            if attempted >= 2:
                reached_lock.set()

    tasks = []
    async with session_factory() as locker:
        await locker.scalar(
            sa.select(AnonymousProfile.id).where(AnonymousProfile.id == owner_id).with_for_update()
        )
        sa.event.listen(integration_engine.sync_engine, "before_cursor_execute", before_execute)
        try:
            tasks = [
                asyncio.create_task(client.post(PATH, headers=authorization(token), json=item))
                for item in (body, next_body)
            ]
            await asyncio.wait_for(reached_lock.wait(), timeout=10)
            assert all(not task.done() for task in tasks)
            await locker.commit()
            results = await asyncio.wait_for(asyncio.gather(*tasks), timeout=10)
        finally:
            sa.event.remove(integration_engine.sync_engine, "before_cursor_execute", before_execute)
            await locker.rollback()
            for task in tasks:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
    assert sorted(result.status_code for result in results) == (
        [200, 201] if identical else [201, 201]
    )
    async with session_factory() as db:
        rows = list(
            await db.scalars(
                sa.select(GuidingIntention)
                .where(GuidingIntention.profile_id == owner_id)
                .order_by(GuidingIntention.started_at)
            )
        )
        assert len(rows) == (1 if identical else 2)
        assert sum(row.ended_at is None for row in rows) == 1
        if not identical:
            assert rows[0].ended_at == rows[1].started_at
        preference = await db.get(InterventionPreference, owner_id)
        assert preference.max_per_24_hours == (1 if rows[-1].suggestion_frequency == "calm" else 4)


async def test_temporal_metric_association_and_set_null_foreign_key(client, session_factory):
    owner_id, token = await create_session(client)
    headers = authorization(token)
    assert (
        await set_consent(client, token, "usage_metrics_processing", "granted")
    ).status_code == 201
    start = datetime.now(UTC) - timedelta(hours=2)
    transition = start + timedelta(minutes=30)
    ids = [uuid4(), uuid4()]
    async with session_factory() as db:
        for index in range(2):
            db.add(
                GuidingIntention(
                    id=ids[index],
                    profile_id=UUID(owner_id),
                    client_guiding_intention_id=uuid4(),
                    area=GuidingIntentionArea.REST,
                    statement_kind=GuidingStatementKind.CUSTOM_LOCAL,
                    suggestion_frequency=SuggestionFrequency.BALANCED,
                    started_at=start if index == 0 else transition,
                    ended_at=transition if index == 0 else None,
                )
            )
        await db.commit()
    for index, (left, right, expected) in enumerate(
        [
            (start, transition, ids[0]),
            (transition, transition + timedelta(minutes=10), ids[1]),
            (transition - timedelta(minutes=5), transition + timedelta(minutes=5), None),
            (start - timedelta(minutes=10), start, None),
        ]
    ):
        response = await client.post(
            "/api/v1/usage-metrics",
            headers=headers,
            json={
                "client_metric_id": str(uuid4()),
                "observed_category": ["rest", "work", "social", "video"][index],
                "category_taxonomy_version": "categories-provisional-v1",
                "window_start": left.isoformat(),
                "window_end": right.isoformat(),
                "observed_duration_seconds": 60,
            },
        )
        assert response.status_code == 201
        assert response.json()["metric"]["guiding_intention_id"] == (
            str(expected) if expected else None
        )
        assert response.json()["metric"]["detection_reason"] == "insufficient_context"
        assert response.json()["intervention"] is None
    async with session_factory() as db:
        await db.execute(sa.delete(GuidingIntention).where(GuidingIntention.id.in_(ids)))
        await db.commit()
        assert (
            list(
                await db.scalars(
                    sa.select(UsageMetric.guiding_intention_id).where(
                        UsageMetric.profile_id == UUID(owner_id)
                    )
                )
            )
            == [None] * 4
        )


async def test_failed_activation_rolls_back_previous_interval_and_frequency(
    client, session_factory
):
    owner_id, token = await create_session(client)
    first = await client.post(PATH, headers=authorization(token), json=payload())
    first_id = UUID(first.json()["id"])
    async with session_factory() as db:
        # Force an INSERT failure after closing the old row, then roll back the transaction.
        def fail_insert(_mapper, _connection, _target):
            raise RuntimeError("synthetic insert failure")

        sa.event.listen(GuidingIntention, "before_insert", fail_insert)
        try:
            with pytest.raises(RuntimeError, match="synthetic insert failure"):
                await activate_guiding_intention(
                    db,
                    UUID(owner_id),
                    GuidingIntentionCreate.model_validate(payload(suggestion_frequency="calm")),
                )
        finally:
            sa.event.remove(GuidingIntention, "before_insert", fail_insert)
            await db.rollback()
    async with session_factory() as db:
        assert (await db.get(GuidingIntention, first_id)).ended_at is None
        assert (await db.get(InterventionPreference, UUID(owner_id))).max_per_24_hours == 4


def test_upgrade_from_0007_preserves_data_snapshots_downgrade_reupgrade(migration_database):
    database = migration_database
    command.upgrade(database.config, OLD_HEAD)
    e = candidate_entities()
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    metrics = sa.Table("usage_metrics", sa.MetaData(), autoload_with=database.engine)
    values = {column.name: getattr(e.metric, column.name) for column in metrics.columns}
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=e.profile.id, improvement_areas=[]))
        db.execute(metrics.insert().values(**values))
        before = dict(db.execute(sa.select(metrics)).mappings().one())
    command.upgrade(database.config, "head")
    assert settings.expected_db_revision == HEAD
    metadata = sa.MetaData()
    guiding = sa.Table("guiding_intentions", metadata, autoload_with=database.engine)
    upgraded_metrics = sa.Table("usage_metrics", metadata, autoload_with=database.engine)
    with database.engine.connect() as db:
        stored = dict(db.execute(sa.select(upgraded_metrics)).mappings().one())
        assert stored == {**before, "guiding_intention_id": None, "coverage_complete": None}
        assert db.scalar(sa.select(sa.func.count()).select_from(guiding)) == 0
        assert db.scalar(sa.text("SELECT version_num FROM alembic_version")) == HEAD
    data = dict(
        id=uuid4(),
        client_guiding_intention_id=uuid4(),
        profile_id=e.profile.id,
        area="rest",
        statement_kind="custom_local",
        statement_key=None,
        suggestion_frequency="calm",
        started_at=datetime.now(UTC),
        ended_at=None,
    )
    with database.engine.begin() as db:
        db.execute(guiding.insert().values(**data))
    # The partial unique index protects against writers bypassing the activation service.
    with pytest.raises(IntegrityError), database.engine.begin() as db:
        db.execute(
            guiding.insert().values(
                **{**data, "id": uuid4(), "client_guiding_intention_id": uuid4()}
            )
        )
    for changes in (
        {"ended_at": data["started_at"]},
        {"area": "uncontrolled"},
        {
            "statement_kind": "preset",
            "statement_key": None,
        },
    ):
        with pytest.raises(IntegrityError), database.engine.begin() as db:
            db.execute(guiding.update().values(**changes))
    command.downgrade(database.config, OLD_HEAD)
    assert "guiding_intentions" not in sa.inspect(database.engine).get_table_names()
    assert "guiding_intention_id" not in {
        c["name"] for c in sa.inspect(database.engine).get_columns("usage_metrics")
    }
    with database.engine.connect() as db:
        assert dict(db.execute(sa.select(metrics)).mappings().one()) == before
    command.upgrade(database.config, "head")
    with database.engine.connect() as db:
        assert dict(db.execute(sa.select(upgraded_metrics)).mappings().one()) == {
            **before,
            "guiding_intention_id": None,
            "coverage_complete": None,
        }


def test_empty_installation_reaches_new_head_and_matches_models(migration_database):
    database = migration_database
    command.upgrade(database.config, "head")
    command.check(database.config)
    with database.engine.connect() as db:
        assert db.scalar(sa.text("SELECT version_num FROM alembic_version")) == HEAD
