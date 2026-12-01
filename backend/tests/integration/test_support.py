from datetime import UTC, datetime, timedelta
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import func, select

from app.api.routes import focus as focus_routes
from app.core.config import settings
from app.domain.enums import FocusOutcome
from app.models import FocusEvent, FocusSession, Intervention, PersonalMessage, UsageMetric
from tests.integration.test_agenda import new_item, new_task
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.test_agenda import agenda_payload, planning_payload

pytestmark = pytest.mark.integration
PATH = "/api/v1/support/context"


@pytest.mark.parametrize(
    "source,archived",
    [
        ("agenda", "goal"),
        ("agenda", "task"),
        ("direct", "goal"),
        ("direct", "task"),
        ("personal_activity", None),
    ],
)
async def test_intervention_resolves_real_focus_goal_through_agenda_or_direct_task(
    client, session_factory, monkeypatch, source, archived
):
    owner, token = await create_session(client)
    _, other_token = await create_session(client)
    headers = authorization(token)
    goal, task = await new_task(client, headers)
    item = None
    if source != "direct":
        item = await new_item(
            client,
            headers,
            agenda_payload() if source == "personal_activity" else planning_payload(task),
        )
    messages = []
    for goal_id in (None, goal["id"]):
        response = await client.post(
            "/api/v1/personal-messages",
            headers=headers,
            json={
                "content": "Recordatorio propio",
                "triggers": ["intervention"],
                "goal_id": goal_id,
            },
        )
        assert response.status_code == 201, response.text
        messages.append(response.json())
    consent = await client.post(
        "/api/v1/privacy/consent-events",
        headers=headers,
        json={
            "consent_type": "usage_metrics_processing",
            "action": "granted",
            "notice_version": settings.usage_metrics_notice_version,
        },
    )
    assert consent.status_code == 201
    clock = Mock(wraps=datetime)
    clock.now.return_value = datetime.now(UTC) - timedelta(minutes=20)
    with monkeypatch.context() as patch:
        patch.setattr(focus_routes, "datetime", clock)
        focus = await client.post(
            "/api/v1/focus-sessions",
            headers=headers,
            json={
                "client_focus_id": str(uuid4()),
                "category": "study",
                "category_taxonomy_version": "categories-provisional-v1",
                "planned_duration_seconds": 1800,
                **(
                    {"goal_task_id": task["id"]} if item is None else {"agenda_item_id": item["id"]}
                ),
            },
        )
    assert focus.status_code == 201, focus.text
    focus_id = focus.json()["id"]
    metric = await client.post(
        "/api/v1/usage-metrics",
        headers=headers,
        json={
            "client_metric_id": str(uuid4()),
            "focus_session_id": focus_id,
            "observed_category": "social",
            "category_taxonomy_version": "categories-provisional-v1",
            "window_start": focus.json()["started_at"],
            "window_end": (datetime.now(UTC) - timedelta(seconds=1)).isoformat(),
            "observed_duration_seconds": 600,
            "opening_count": 4,
            "coverage_complete": True,
        },
    )
    assert metric.status_code == 201, metric.text
    intervention = metric.json()["intervention"]
    assert intervention is not None
    async with session_factory() as db:
        stored_focus = await db.get(FocusSession, UUID(focus_id))
        stored_intervention = await db.get(Intervention, UUID(intervention["id"]))
        stored_metric = await db.get(UsageMetric, stored_intervention.usage_metric_id)
        assert stored_focus.profile_id == stored_metric.profile_id == UUID(owner)
        assert stored_metric.focus_session_id == stored_focus.id
        if item is not None:
            assert stored_focus.agenda_item_id == UUID(item["id"])
            assert stored_focus.goal_task_id is None
        else:
            assert stored_focus.goal_task_id == UUID(task["id"])
            assert stored_focus.agenda_item_id is None
    payload = {"trigger": "intervention", "intervention_id": intervention["id"]}
    result = await client.post(PATH, headers=headers, json=payload)
    assert result.status_code == 200, result.text
    expected = messages[0] if source == "personal_activity" else messages[1]
    assert result.json()["message"]["id"] == expected["id"]
    assert result.json()["message_reason"] == (
        "general" if source == "personal_activity" else "goal"
    )
    foreign = await client.post(PATH, headers=authorization(other_token), json=payload)
    assert foreign.status_code == 404
    assert (
        await client.post(PATH, headers=headers, json={**payload, "goal_id": goal["id"]})
    ).status_code == 422
    if archived is not None:
        url = f"/api/v1/goals/{goal['id']}"
        if archived == "task":
            url += f"/tasks/{task['id']}"
        assert (await client.delete(url, headers=headers)).status_code == 204
        result = await client.post(PATH, headers=headers, json=payload)
        assert result.json()["message"]["id"] == messages[0]["id"]
    empty = await client.post(
        PATH, headers=headers, json={**payload, "excluded_message_ids": [m["id"] for m in messages]}
    )
    assert empty.json()["message"] is None


async def test_postgres_context_selection_focus_evidence_isolation_and_live_archive(
    client, session_factory
):
    owner, token = await create_session(client)
    _, other_token = await create_session(client)
    headers = authorization(token)
    goal, _ = await new_task(client, headers)
    messages = []
    for goal_id in (None, goal["id"]):
        response = await client.post(
            "/api/v1/personal-messages",
            headers=headers,
            json={"content": "Mensaje de prueba", "triggers": ["start"], "goal_id": goal_id},
        )
        assert response.status_code == 201, response.text
        messages.append(response.json())
    async with session_factory() as db:
        for index in range(3):
            start = datetime.now(UTC) - timedelta(days=index + 1)
            focus = FocusSession(
                id=uuid4(),
                profile_id=UUID(owner),
                category="study",
                category_taxonomy_version="categories-provisional-v1",
                timing_version="focus-v1",
                planned_duration_seconds=2400,
                started_at=start,
                ended_at=start + timedelta(minutes=40),
                outcome=FocusOutcome.COMPLETED,
            )
            db.add(focus)
            await db.flush()
            for sequence, (minutes, phase, action) in enumerate(
                [
                    (0, "work", "start"),
                    (10, "paused_work", "pause"),
                    (15, "work", "resume"),
                    (40, "ended", "completed"),
                ],
                1,
            ):
                db.add(
                    FocusEvent(
                        profile_id=UUID(owner),
                        focus_session_id=focus.id,
                        sequence=sequence,
                        client_event_id=uuid4(),
                        occurred_at=start + timedelta(minutes=minutes),
                        phase_after=phase,
                        action=action,
                        payload_fingerprint="a" * 64,
                    )
                )
        await db.commit()
    payload = {"trigger": "start", "goal_id": goal["id"]}
    result = await client.post(PATH, headers=headers, json=payload)
    assert result.status_code == 200, result.text
    data = result.json()
    assert data["message"]["id"] == messages[1]["id"] and data["message_reason"] == "goal"
    assert data["recommendation"]["focus_minutes"] == 25
    assert data["recommendation"]["break_minutes"] == 5
    assert data["recommendation"]["sample_size"] == 3
    excluded = await client.post(
        PATH, headers=headers, json={**payload, "excluded_message_ids": [messages[1]["id"]]}
    )
    assert excluded.json()["message"]["id"] == messages[0]["id"]
    foreign = await client.post(PATH, headers=authorization(other_token), json=payload)
    assert foreign.status_code == 404
    isolated = await client.post(
        PATH, headers=authorization(other_token), json={"trigger": "start"}
    )
    assert isolated.json()["message"] is None
    assert isolated.json()["recommendation"]["focus_minutes"] is None
    assert isolated.json()["recommendation"]["sample_size"] == 0
    assert (
        await client.patch(
            "/api/v1/personal-messages/" + messages[1]["id"],
            headers=headers,
            json={"active": False},
        )
    ).status_code == 200
    result = await client.post(PATH, headers=headers, json=payload)
    assert result.json()["message"]["id"] == messages[0]["id"]
    assert (await client.delete("/api/v1/profiles/me", headers=headers)).status_code == 200
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(PersonalMessage)
                .where(PersonalMessage.profile_id == UUID(owner))
            )
            == 0
        )
