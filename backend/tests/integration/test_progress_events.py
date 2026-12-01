"""Task state and progress events share the owner lock and PostgreSQL transaction."""

from datetime import UTC, datetime, timedelta
from unittest.mock import Mock
from uuid import UUID

import pytest
from sqlalchemy import event, select

from app.models import AgendaItem, GoalTask, ProgressEvent
from app.services import agenda, goals
from tests.integration.test_agenda import concurrent_requests, new_item, new_task
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.test_agenda import PATH, agenda_payload, planning_payload

pytestmark = pytest.mark.integration


async def task_events(session_factory, owner_id):
    async with session_factory() as db:
        return list(
            await db.scalars(
                select(ProgressEvent)
                .where(ProgressEvent.profile_id == UUID(owner_id))
                .order_by(ProgressEvent.occurred_at)
            )
        )


async def test_agenda_transitions_reach_analytics_once_and_preserve_owner_isolation(
    client, session_factory, monkeypatch
):
    owner_id, token = await create_session(client)
    other_id, other_token = await create_session(client)
    headers, foreign_headers = authorization(token), authorization(other_token)
    goal, task = await new_task(client, headers)
    item = await new_item(client, headers, planning_payload(task))
    url = PATH + "/items/" + item["id"]
    task_url = f"/api/v1/goals/{goal['id']}/tasks/{task['id']}"
    day = (datetime.now(UTC) - timedelta(days=2)).replace(hour=12)
    clock = Mock(wraps=datetime)
    monkeypatch.setattr(agenda, "datetime", clock)
    monkeypatch.setattr(goals, "datetime", clock)

    forbidden = await client.patch(url, headers=foreign_headers, json={"is_completed": True})
    assert forbidden.status_code == 404
    assert await task_events(session_factory, owner_id) == []
    assert await task_events(session_factory, other_id) == []

    for body in ({}, {"is_completed": False}):
        assert (await client.patch(url, headers=headers, json=body)).status_code == 200
    assert await task_events(session_factory, owner_id) == []

    for index, state in enumerate((True, False)):
        occurred_at = day + timedelta(minutes=index)
        clock.now.return_value = occurred_at
        result = await client.patch(url, headers=headers, json={"is_completed": state})
        assert result.status_code == 200, result.text
        assert result.json()["completed_at"] == result.json()["task"]["completed_at"]
        if state:
            assert datetime.fromisoformat(result.json()["completed_at"]) == occurred_at
        else:
            assert result.json()["completed_at"] is None
        for repeat_url, body in (
            (url, {"is_completed": state}),
            (url, {}),
            (task_url, {"is_completed": state}),
            (task_url, {}),
        ):
            repeat = await client.patch(repeat_url, headers=headers, json=body)
            assert repeat.status_code == 200
            assert repeat.json()["completed_at"] == result.json()["completed_at"]
        events = await task_events(session_factory, owner_id)
        assert [e.is_completed for e in events] == [True, False][: index + 1]
        assert events[-1].occurred_at == occurred_at
        assert all(e.goal_id == UUID(goal["id"]) and e.task_id == UUID(task["id"]) for e in events)
        report = await client.get(
            "/api/v1/analytics/report",
            headers=headers,
            params={"start_date": day.date().isoformat(), "end_date": day.date().isoformat()},
        )
        assert report.status_code == 200, report.text
        for bucket in (report.json()["period"], report.json()["daily"][0]):
            assert bucket["tasks_completed_events"] == 1
            assert bucket["tasks_reopened_events"] == index
            assert bucket["goals_completed_events"] == bucket["goals_reopened_events"] == 0

    personal = await new_item(client, headers, agenda_payload())
    for state in (True, False):
        assert (
            await client.patch(
                PATH + "/items/" + personal["id"], headers=headers, json={"is_completed": state}
            )
        ).status_code == 200
    assert len(await task_events(session_factory, owner_id)) == 2
    foreign_report = await client.get("/api/v1/analytics/report", headers=foreign_headers)
    assert foreign_report.json()["period"]["tasks_completed_events"] == 0
    assert foreign_report.json()["period"]["tasks_reopened_events"] == 0


@pytest.mark.parametrize("entry_point", ["agenda", "task"])
@pytest.mark.parametrize("failure_model", [GoalTask, ProgressEvent])
async def test_task_state_schedule_and_event_rollback_together_on_write_error(
    client, session_factory, entry_point, failure_model
):
    owner_id, token = await create_session(client)
    headers = authorization(token)
    goal, task = await new_task(client, headers)
    item = await new_item(client, headers, planning_payload(task))
    url = (
        PATH + "/items/" + item["id"]
        if entry_point == "agenda"
        else f"/api/v1/goals/{goal['id']}/tasks/{task['id']}"
    )

    def fail_write(_mapper, _connection, target):
        if (target.task_id if isinstance(target, ProgressEvent) else target.id) == UUID(task["id"]):
            raise RuntimeError("injected progress write failure")

    hook = "after_insert" if failure_model is ProgressEvent else "after_update"
    event.listen(failure_model, hook, fail_write)
    try:
        with pytest.raises(RuntimeError, match="injected progress write failure"):
            await client.patch(url, headers=headers, json={"is_completed": True, "position": 8})
    finally:
        event.remove(failure_model, hook, fail_write)
    async with session_factory() as db:
        stored_task = await db.get(GoalTask, UUID(task["id"]))
        stored_item = await db.get(AgendaItem, UUID(item["id"]))
        assert stored_task.completed_at is None
        assert stored_task.position == task["position"]
        assert stored_item.position == item["position"]
    assert await task_events(session_factory, owner_id) == []


async def test_agenda_and_task_concurrent_completion_create_one_event(
    client, session_factory, integration_engine
):
    owner_id, token = await create_session(client)
    headers = authorization(token)
    goal, task = await new_task(client, headers)
    item = await new_item(client, headers, planning_payload(task))
    responses = await concurrent_requests(
        client,
        session_factory,
        integration_engine,
        owner_id,
        headers,
        [
            ("PATCH", PATH + "/items/" + item["id"], {"is_completed": True}),
            (
                "PATCH",
                f"/api/v1/goals/{goal['id']}/tasks/{task['id']}",
                {"is_completed": True},
            ),
        ],
    )
    assert [r.status_code for r in responses] == [200, 200]
    assert responses[0].json()["completed_at"] == responses[1].json()["completed_at"]
    events = await task_events(session_factory, owner_id)
    assert len(events) == 1 and events[0].is_completed
    assert events[0].occurred_at == datetime.fromisoformat(responses[0].json()["completed_at"])
