import json
import os
import subprocess
import sys
from datetime import UTC, datetime
from uuid import uuid4

import pytest
from sqlalchemy import func, select

from app.core.security import generate_session_token
from app.models import Account, AnonymousProfile, FocusSession, HabitCompletion, WellbeingCheckIn
from scripts.demo.seed_demo_account import DEMO_PASSWORD, DEMO_ZONE, seed_demo_account

pytestmark = pytest.mark.integration


async def test_demo_is_idempotent_isolated_and_readable_through_api(client, session_factory):
    async with session_factory.begin() as db:
        other = AnonymousProfile(id=uuid4())
        db.add(other)
        await db.flush()
        untouched = WellbeingCheckIn(
            id=uuid4(),
            profile_id=other.id,
            recorded_at=datetime.now(UTC),
            time_zone="UTC",
            mood=2,
            energy=2,
        )
        db.add(untouched)
        seeded = await seed_demo_account(db)
    login = {
        "email": seeded["email"],
        "password": DEMO_PASSWORD,
        "client_session_token": generate_session_token(),
    }
    response = await client.post("/api/v1/auth/login", json=login)
    assert response.status_code == 200, response.text
    assert response.json()["profile_id"] == seeded["profile_id"]
    headers = {"Authorization": f"Bearer {login['client_session_token']}"}
    async with session_factory.begin() as db:
        assert await seed_demo_account(db) == seeded
    assert (await client.get("/api/v1/sessions/me", headers=headers)).status_code == 200
    async with session_factory() as db:
        assert await db.get(WellbeingCheckIn, (untouched.id, other.id)) is not None
        owner = (
            await db.scalar(select(Account).where(Account.email == seeded["email"]))
        ).profile_id
        assert (
            await db.scalar(
                select(func.count())
                .select_from(FocusSession)
                .where(FocusSession.profile_id == owner)
            )
            == 14
        )
        assert (
            await db.scalar(
                select(func.count())
                .select_from(HabitCompletion)
                .where(HabitCompletion.profile_id == owner)
            )
            == 40
        )
    consent = (await client.get("/api/v1/privacy/consents", headers=headers)).json()
    assert len(consent) == 4 and all(c["is_active"] and c["is_current"] for c in consent)
    focuses = await client.get("/api/v1/focus-sessions?limit=100", headers=headers)
    assert focuses.status_code == 200, focuses.text
    assert len(focuses.json()) == 14
    assert {f["category"] for f in focuses.json()} == {"study", "work", "wellbeing"}
    assert all(
        f["effective_duration_seconds"] == f["planned_duration_seconds"] for f in focuses.json()
    )
    assert {f["effective_duration_seconds"] for f in focuses.json()} == {1500, 3000}
    report = await client.get(
        "/api/v1/analytics/report?period=last_31_days&time_zone=America/Santiago", headers=headers
    )
    assert report.status_code == 200, report.text
    period = report.json()["period"]
    assert period["focus_effective_seconds"] > 0
    assert period["habits_completed"] == 40
    assert period["tasks_completed_events"] == 3
    assert period["interventions_generated"] == 3
    assert period["pause_effective_seconds"] == 14 * 120
    assert period["usage_seconds"] > 0
    catalog = await client.get("/api/v1/catalog/labels", headers=headers)
    assert catalog.status_code == 200
    assert (await client.get("/api/v1/catalog/labels")).status_code == 401
    assert catalog.json()["demo.habit.read"]["title"] == "Lectura técnica"
    for path in [
        "goals",
        "habits",
        "guiding-intentions/current",
        f"agenda/day?date={datetime.now(DEMO_ZONE).date()}",
        "wellbeing-check-ins",
        "interventions",
    ]:
        result = await client.get(f"/api/v1/{path}", headers=headers)
        assert result.status_code == 200, (path, result.text)
    habits = (await client.get("/api/v1/habits", headers=headers)).json()
    assert len(habits) == 3
    assert "password_hash" not in catalog.text and DEMO_PASSWORD not in catalog.text


async def test_failure_rolls_back_entire_seed(session_factory):
    email = "rollback-demo@eunora.app"
    with pytest.raises(RuntimeError, match="rollback"):
        async with session_factory.begin() as db:
            await seed_demo_account(db, email=email)
            raise RuntimeError("rollback")
    async with session_factory() as db:
        assert await db.scalar(select(Account).where(Account.email == email)) is None


def test_module_rejects_external_url_and_uses_configured_email(integration_engine):
    env = {
        **os.environ,
        "DATABASE_URL": "invalid-sentinel",
        "DEMO_ACCOUNT_EMAIL": "cli-demo@eunora.app",
    }
    rejected = subprocess.run(
        [sys.executable, "-m", "scripts.demo.seed_demo_account"],
        env=env,
        capture_output=True,
    )
    assert rejected.returncode != 0
    del env["DATABASE_URL"]
    for _ in range(2):
        result = subprocess.run(
            [sys.executable, "-m", "scripts.demo.seed_demo_account"],
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )
        assert result.returncode == 0, result.stdout
        assert json.loads(result.stdout)["email"] == env["DEMO_ACCOUNT_EMAIL"]
