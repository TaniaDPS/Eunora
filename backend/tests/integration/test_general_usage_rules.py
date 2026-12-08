"""BE-9 transactions and constraints on guarded disposable PostgreSQL 16."""

from datetime import UTC, datetime, timedelta
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy.exc import IntegrityError

from alembic import command
from app.api.routes import focus as focus_routes
from app.api.routes import interventions as intervention_routes
from app.api.routes import preferences as preference_routes
from app.core.config import settings
from app.domain.enums import GuidingIntentionArea
from app.models import AnonymousProfile, GuidingIntention, Intervention, InterventionPreference
from app.services import focus, metrics
from tests.integration.test_general_usage import contend
from tests.integration.test_general_usage import general as general
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.test_focus_contract import focus_payload
from tests.test_general_usage import payload as base_payload

pytestmark = pytest.mark.integration
PREFERENCES = "/api/v1/profiles/me/intervention-preferences"


@pytest.fixture
async def rules(general, session_factory, monkeypatch):
    clock = Mock()
    clock.now.return_value = general.begin + timedelta(minutes=5)
    for module in (metrics, intervention_routes, preference_routes):
        monkeypatch.setattr(module, "datetime", clock)
    async with session_factory() as db:
        guiding = await db.get(GuidingIntention, general.guiding_id)
        guiding.area = GuidingIntentionArea.SOCIAL_MEDIA
        pref = await db.get(InterventionPreference, general.owner_id)
        pref.recreational_daily_limit_seconds = 300
        pref.general_rules_valid_from = general.begin - timedelta(minutes=1)
        pref.max_per_24_hours = 4
        await db.commit()
    general.clock = clock
    return general


async def count_alerts(session_factory, owner_id):
    async with session_factory() as db:
        return await db.scalar(
            sa.select(sa.func.count())
            .select_from(Intervention)
            .where(Intervention.profile_id == owner_id)
        )


@pytest.mark.parametrize("area", ["social_media", "rest"])
async def test_be2_and_be9_share_balanced_quota_in_both_directions(
    client, rules, session_factory, monkeypatch, area
):
    for module in (focus, focus_routes):
        monkeypatch.setattr(module, "datetime", rules.clock)
    async with session_factory() as db:
        guiding = await db.get(GuidingIntention, rules.guiding_id)
        guiding.area = GuidingIntentionArea(area)
        pref = await db.get(InterventionPreference, rules.owner_id)
        pref.rest_start = (rules.begin - timedelta(hours=1)).time()
        pref.rest_end = (rules.begin + timedelta(hours=2)).time()
        pref.rest_minimum_usage_seconds = 300
        await db.commit()
    assert (
        await client.patch(PREFERENCES, headers=rules.headers, json={"max_per_24_hours": 2})
    ).status_code == 200

    async def start_focus(minute):
        rules.clock.now.return_value = rules.begin + timedelta(minutes=minute)
        response = await client.post(
            "/api/v1/focus-sessions", headers=rules.headers, json=focus_payload()
        )
        assert response.status_code == 201, response.text
        return response.json()["id"]

    async def focus_metric(focus_id, minute):
        rules.clock.now.return_value = rules.begin + timedelta(minutes=minute + 5)
        body = base_payload(
            capture_context=None,
            focus_session_id=focus_id,
            window_start=(rules.begin + timedelta(minutes=minute)).isoformat(),
            window_end=rules.clock.now.return_value.isoformat(),
            observed_duration_seconds=300,
            coverage_complete=True,
        )
        return await rules.post(body)

    first_focus = await start_focus(0)
    first = await focus_metric(first_focus, 0)
    assert first.status_code == 201, first.text
    assert first.json()["intervention"]["strategy_version"] == "rules-session-v1"
    finished = await client.patch(
        f"/api/v1/focus-sessions/{first_focus}/finish",
        headers=rules.headers,
        json={
            "client_finish_id": str(uuid4()),
            "outcome": "abandoned",
            "ended_at": rules.clock.now.return_value.isoformat(),
        },
    )
    assert finished.status_code == 200, finished.text
    rules.clock.now.return_value = rules.begin + timedelta(minutes=10)
    second = await rules.post(
        base_payload(
            window_start=(rules.begin + timedelta(minutes=5)).isoformat(),
            window_end=rules.clock.now.return_value.isoformat(),
            observed_duration_seconds=300,
        )
    )
    assert second.status_code == 201, second.text
    assert second.json()["intervention"]["strategy_version"] == "rules-general-v1"
    next_focus = await start_focus(10)
    third = await focus_metric(next_focus, 10)
    assert third.status_code == 201, third.text
    assert third.json()["metric"]["divergence_detected"] is True
    assert third.json()["intervention"] is None
    assert await count_alerts(session_factory, rules.owner_id) == 2


async def test_three_concurrent_categories_reach_threshold_once(
    rules, session_factory, integration_engine
):
    bodies = [
        rules.payload(observed_category=category, observed_duration_seconds=seconds)
        for category, seconds in (("social", 120), ("video", 90), ("entertainment", 90))
    ]
    results = await contend(
        rules,
        session_factory,
        integration_engine,
        [lambda body=body: rules.post(body) for body in bodies],
    )
    assert [r.status_code for r in results] == [201, 201, 201]
    assert sum(r.json()["intervention"] is not None for r in results) == 1
    assert await count_alerts(session_factory, rules.owner_id) == 1
    for body, result in zip(bodies, results, strict=True):
        retry = await rules.post(body)
        assert retry.status_code == 200
        assert retry.json()["metric"] == result.json()["metric"]
        assert retry.json()["intervention"] == result.json()["intervention"]


async def test_concurrent_threshold_crossing_windows_share_suppression(
    rules, session_factory, integration_engine
):
    end = rules.begin + timedelta(minutes=5)
    rules.clock.now.return_value = end + timedelta(minutes=5)
    bodies = [
        rules.payload(observed_duration_seconds=300),
        base_payload(
            window_start=end.isoformat(),
            window_end=(end + timedelta(minutes=5)).isoformat(),
            observed_duration_seconds=300,
        ),
    ]
    results = await contend(
        rules,
        session_factory,
        integration_engine,
        [lambda body=body: rules.post(body) for body in bodies],
    )
    assert [r.status_code for r in results] == [201, 201]
    assert sum(r.json()["intervention"] is not None for r in results) == 1
    assert await count_alerts(session_factory, rules.owner_id) == 1


async def test_sleep_categories_concurrently_share_one_night_decision(
    rules, session_factory, integration_engine
):
    async with session_factory() as db:
        guiding = await db.get(GuidingIntention, rules.guiding_id)
        guiding.area = GuidingIntentionArea.REST
        pref = await db.get(InterventionPreference, rules.owner_id)
        pref.rest_start = (rules.begin - timedelta(hours=1)).time()
        pref.rest_end = (rules.begin + timedelta(hours=2)).time()
        pref.rest_minimum_usage_seconds = 300
        await db.commit()
    bodies = [
        rules.payload(observed_category=category, observed_duration_seconds=100)
        for category in ("work", "communication", "wellbeing")
    ]
    results = await contend(
        rules,
        session_factory,
        integration_engine,
        [lambda body=body: rules.post(body) for body in bodies],
    )
    assert [r.status_code for r in results] == [201, 201, 201]
    alerts = [r.json()["intervention"] for r in results if r.json()["intervention"]]
    assert len(alerts) == 1
    assert alerts[0]["reason_code"] == "rest_usage_minimum_reached"
    assert alerts[0]["recommended_action"]["exercise_id"] == "breathing"
    assert await count_alerts(session_factory, rules.owner_id) == 1


@pytest.mark.parametrize("mode", ["preference", "revoke", "intention"])
async def test_decision_races_with_restricting_owner_mutation(
    client, rules, session_factory, integration_engine, mode
):
    async def restrict():
        if mode == "preference":
            return await client.patch(
                PREFERENCES, headers=rules.headers, json={"suggestions_enabled": False}
            )
        if mode == "revoke":
            return await client.post(
                "/api/v1/privacy/consent-events",
                headers=rules.headers,
                json={
                    "client_event_id": str(uuid4()),
                    "consent_type": "usage_metrics_processing",
                    "action": "revoked",
                    "notice_version": settings.usage_metrics_general_notice_version,
                },
            )
        return await client.post(
            "/api/v1/guiding-intentions",
            headers=rules.headers,
            json={
                "client_guiding_intention_id": str(uuid4()),
                "area": "emotional_wellbeing",
                "statement_kind": "custom_local",
                "suggestion_frequency": "balanced",
            },
        )

    results = await contend(
        rules,
        session_factory,
        integration_engine,
        [lambda: rules.post(rules.payload(observed_duration_seconds=300)), restrict],
    )
    assert results[0].status_code in (201, 403)
    assert results[1].status_code in (200, 201)
    eligible = await client.get(
        "/api/v1/interventions?deliverable_only=true", headers=rules.headers
    )
    assert eligible.status_code == 200 and eligible.json() == []
    assert await count_alerts(session_factory, rules.owner_id) <= 1


async def test_owner_suppression_and_evidence_do_not_leak(client, rules, session_factory):
    from tests.integration.test_anonymous_flow import authorization, create_session

    assert (await rules.post(rules.payload(observed_duration_seconds=300))).json()["intervention"]
    other_id, token = await create_session(client)
    async with session_factory() as db:
        # Holding another owner's lock must not serialize this owner's read.
        await db.scalar(
            sa.select(AnonymousProfile.id)
            .where(AnonymousProfile.id == rules.owner_id)
            .with_for_update()
        )
        result = await client.get(
            "/api/v1/interventions?deliverable_only=true", headers=authorization(token)
        )
        assert result.status_code == 200 and result.json() == []
        await db.rollback()
    assert await count_alerts(session_factory, UUID(other_id)) == 0


def test_additive_preferences_migration_preserves_existing_values_and_roundtrips(
    migration_database,
):
    database = migration_database
    command.upgrade(database.config, "20261203_0026")
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    prefs = sa.Table("intervention_preferences", sa.MetaData(), autoload_with=database.engine)
    owner_id = uuid4()
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=owner_id, improvement_areas=[]))
        db.execute(
            prefs.insert().values(
                profile_id=owner_id,
                time_zone="America/Santiago",
                max_per_24_hours=1,
                suggestions_enabled=False,
                intention_deviation_enabled=True,
                support_style="reflective",
                notifications_enabled=True,
                updated_at=datetime.now(UTC),
            )
        )
        before = dict(db.execute(sa.select(prefs)).mappings().one())
    command.upgrade(database.config, "head")
    current = sa.Table("intervention_preferences", sa.MetaData(), autoload_with=database.engine)
    with database.engine.connect() as db:
        row = dict(db.execute(sa.select(current)).mappings().one())
        assert row == {
            **before,
            **dict.fromkeys(
                (
                    "recreational_daily_limit_seconds",
                    "rest_start",
                    "rest_end",
                    "rest_minimum_usage_seconds",
                    "general_rules_valid_from",
                )
            ),
        }
        assert db.scalar(sa.text("SELECT version_num FROM alembic_version")) == "20261207_0031"
    for values in (
        {"recreational_daily_limit_seconds": 0},
        {"rest_start": "22:00:00"},
        {"rest_start": "22:00:00", "rest_end": "22:00:00", "rest_minimum_usage_seconds": 300},
    ):
        with pytest.raises(IntegrityError), database.engine.begin() as db:
            db.execute(current.update().values(**values))
    command.downgrade(database.config, "20261203_0026")
    with database.engine.connect() as db:
        assert dict(db.execute(sa.select(prefs)).mappings().one()) == before
    command.upgrade(database.config, "head")
    assert settings.expected_db_revision == "20261207_0031"
