from datetime import UTC, datetime, timedelta
from unittest.mock import Mock
from uuid import uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy import func, select

from alembic import command
from app.domain.enums import FocusOutcome
from app.models import (
    FocusEvent,
    FocusSession,
    Intervention,
    InterventionResponseEvent,
    ProgressEvent,
    UsageMetric,
)
from app.models.exercise_executions import ExerciseExecution
from app.services import goals
from tests.integration.test_agenda import snapshot
from tests.integration.test_intervention_responses import (
    authorization,
    create_intervention,
    create_session,
)
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.test_habits import habit_payload

pytestmark = pytest.mark.integration


async def test_controlled_sources_zone_owner_isolation_and_cascade(
    client, session_factory, monkeypatch
):
    profile, intervention_id, token = await create_intervention(client)
    other, other_token = await create_session(client)
    headers = authorization(token)
    day = (datetime.now(UTC) - timedelta(days=2)).replace(
        hour=12, minute=0, second=0, microsecond=0
    )
    clock = Mock(wraps=datetime)
    clock.now.return_value = day
    monkeypatch.setattr(goals, "datetime", clock)
    habit_response = await client.post("/api/v1/habits", headers=headers, json=habit_payload())
    assert habit_response.status_code == 201
    assert (
        await client.post(
            f"/api/v1/habits/{habit_response.json()['id']}/completions",
            headers=headers,
            json={"client_completion_id": str(uuid4()), "completed_on": day.date().isoformat()},
        )
    ).status_code == 201
    assert (
        await client.post(
            f"/api/v1/interventions/{intervention_id}/responses",
            headers=headers,
            json={"client_response_id": str(uuid4()), "action": "accepted"},
        )
    ).status_code == 200
    goal = (
        await client.post(
            "/api/v1/goals",
            headers=headers,
            json={"client_goal_id": str(uuid4()), "label_kind": "custom_local"},
        )
    ).json()
    task = (
        await client.post(
            f"/api/v1/goals/{goal['id']}/tasks",
            headers=headers,
            json={"client_task_id": str(uuid4()), "label_kind": "custom_local"},
        )
    ).json()
    for resource in [
        f"/api/v1/goals/{goal['id']}",
        f"/api/v1/goals/{goal['id']}/tasks/{task['id']}",
    ]:
        for state in [True, True, False, False, True]:
            assert (
                await client.patch(resource, headers=headers, json={"is_completed": state})
            ).status_code == 200
    async with session_factory() as db:
        intervention = await db.get(Intervention, intervention_id)
        intervention.generated_at = day
        response_event = await db.scalar(
            select(InterventionResponseEvent).where(
                InterventionResponseEvent.intervention_id == intervention_id
            )
        )
        response_event.responded_at = day
        original = await db.scalar(select(UsageMetric).where(UsageMetric.profile_id == profile))
        values = {
            column.key: getattr(original, column.key) for column in original.__table__.columns
        }
        for category, seconds in [("social", 300), ("study", 600)]:
            db.add(
                UsageMetric(
                    **{
                        **values,
                        "id": uuid4(),
                        "client_metric_id": uuid4(),
                        "window_start": day,
                        "window_end": day + timedelta(minutes=30),
                        "window_duration_seconds": 1800,
                        "observed_category": category,
                        "observed_duration_seconds": seconds,
                        "coverage_complete": True,
                    }
                )
            )
        for owner in [profile, other]:
            focus = FocusSession(
                id=uuid4(),
                profile_id=owner,
                category="study",
                category_taxonomy_version="categories-provisional-v1",
                planned_duration_seconds=1500,
                started_at=day,
                ended_at=day + timedelta(minutes=25),
                outcome=FocusOutcome.COMPLETED,
                timing_version="focus-v1",
            )
            db.add(focus)
            await db.flush()
            for sequence, (minutes, phase, action) in enumerate(
                [
                    (0, "work", "start"),
                    (10, "paused_work", "pause"),
                    (15, "work", "resume"),
                    (25, "ended", "completed"),
                ],
                1,
            ):
                db.add(
                    FocusEvent(
                        profile_id=owner,
                        focus_session_id=focus.id,
                        client_event_id=uuid4(),
                        sequence=sequence,
                        occurred_at=day + timedelta(minutes=minutes),
                        phase_after=phase,
                        action=action,
                        payload_fingerprint="a" * 64,
                    )
                )
            db.add(
                ExerciseExecution(
                    id=uuid4(),
                    profile_id=owner,
                    exercise_id="breathing",
                    status="completed",
                    started_at=day,
                    ended_at=day + timedelta(seconds=60),
                    client_finish_id=uuid4(),
                    effective_seconds=60,
                )
            )
        await db.commit()
    params = {
        "start_date": day.date().isoformat(),
        "end_date": day.date().isoformat(),
        "time_zone": "America/Santiago",
        "profile_id": str(other),
    }
    response = await client.get("/api/v1/analytics/report", headers=headers, params=params)
    assert response.status_code == 200, response.text
    body = response.json()
    period = body["period"]
    assert period["usage_seconds"] == 900
    assert period["focus_effective_seconds"] == 1200
    assert period["pauses_completed"] == 1
    assert period["pause_effective_seconds"] == 60
    assert period["habits_completed"] == 1
    assert period["interventions_generated"] == 1
    assert period["intervention_responses"] == {"accepted": 1}
    assert all(hour["habits_completed"] is None for hour in body["hourly"])
    assert period["goals_completed_events"] == 2 and period["goals_reopened_events"] == 1
    assert period["tasks_completed_events"] == 2 and period["tasks_reopened_events"] == 1
    assert body["goals_completed_current"] == 1 and body["goals_completed_in_period_current"] == 1
    assert body["usage_change_percent"] is None
    assert "profile_id" not in str(body)
    other_body = (
        await client.get(
            "/api/v1/analytics/report", headers=authorization(other_token), params=params
        )
    ).json()
    assert other_body["period"]["usage_seconds"] is None
    assert other_body["period"]["goals_completed_events"] == 0
    assert (await client.delete("/api/v1/profiles/me", headers=headers)).status_code == 200
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(ProgressEvent)
                .where(ProgressEvent.profile_id == profile)
            )
            == 0
        )


@pytest.mark.parametrize(
    "query",
    [
        {"time_zone": "Invalid/Zone"},
        {"start_date": "2026-01-02", "end_date": "2026-01-01"},
        {"start_date": "2026-01-01", "end_date": "2026-03-01"},
        {"end_date": "2099-01-01"},
        {"period": "invalid"},
    ],
)
async def test_invalid_analytics_queries_are_rejected(client, query):
    _, token = await create_session(client)
    assert (
        await client.get("/api/v1/analytics/report", headers=authorization(token), params=query)
    ).status_code == 422


def test_migration_preserves_existing_rows_without_inventing_progress(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261110_0019")
    tables = [n for n in sa.inspect(database.engine).get_table_names() if n != "alembic_version"]
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=uuid4(), improvement_areas=[]))
    before = snapshot(database.engine, tables)
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, tables) == before
    with database.engine.connect() as db:
        assert db.scalar(sa.text("SELECT count(*) FROM progress_events")) == 0
    command.downgrade(database.config, "20261110_0019")
    assert snapshot(database.engine, tables) == before
    command.upgrade(database.config, "head")
    command.check(database.config)
