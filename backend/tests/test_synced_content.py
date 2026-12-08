import json
from uuid import UUID, uuid4

import pytest

from app.core.security import generate_session_token
from app.models import AgendaItem, Goal, GoalTask, Habit
from app.services import agenda_planning
from app.services.agenda_planning import PlanningContext
from tests.test_accounts import PASSWORD
from tests.test_agenda import agenda_payload, planning_payload
from tests.test_agenda_planning import DAY, NOW, apply, preview, request_for
from tests.test_goals import goal_payload, task_payload
from tests.test_goals import h as h
from tests.test_habits import habit_payload
from tests.test_owner_isolation import owners_client as owners_client

GOALS = "/api/v1/goals"
HABITS = "/api/v1/habits"
AGENDA = "/api/v1/agenda"


async def second_device(h):
    credentials = {"email": f"{uuid4()}@example.org", "password": PASSWORD}
    owner = h.owner.headers
    registered = await h.client.post("/api/v1/auth/register", headers=owner, json=credentials)
    assert registered.status_code == 201, registered.text
    token = generate_session_token()
    login = await h.client.post(
        "/api/v1/auth/login", json={**credentials, "client_session_token": token}
    )
    assert login.status_code == 200, login.text
    assert login.json()["profile_id"] == str(h.owner.profile_id)
    return {"Authorization": f"Bearer {token}"}


def version(headers, row):
    # The SQLite HTTP harness reads naive timestamps; PostgreSQL supplies an offset.
    observed = row["updated_at"]
    if not observed.endswith("Z") and "+" not in observed:
        observed += "Z"
    return {**headers, "If-Match": f'"{observed}"'}


async def create(client, path, headers, payload):
    response = await client.post(path, headers=headers, json=payload)
    assert response.status_code == 201, response.text
    return response.json()


async def patch(client, path, headers, payload):
    response = await client.patch(path, headers=headers, json=payload)
    assert response.status_code == 200, response.text
    return response.json()


async def test_content_from_two_sessions_and_export_and_delete(h, caplog):
    owner = h.owner.headers
    device = await second_device(h)
    client = h.client
    goal_body = goal_payload(
        title="Terminar proyecto",
        category="study",
        timeframe={"mode": "date", "date": "2026-12-18"},
    )
    goal = await create(client, GOALS, owner, goal_body)
    goal_path = f"{GOALS}/{goal['id']}"
    tasks = goal_path + "/tasks"
    task = await create(client, tasks, owner, task_payload(title="Revisar material", position=3))
    habit = await create(
        client, HABITS, owner, habit_payload(goal_id=goal["id"], title="Leer", category="other")
    )
    agenda_path = AGENDA + "/items"
    activity = await create(
        client,
        agenda_path,
        owner,
        agenda_payload(
            title="Preparar materiales",
            category="personal",
            goal_id=goal["id"],
            estimated_duration_minutes=25,
        ),
    )
    for path, row in (
        (goal_path, goal),
        (f"{tasks}/{task['id']}", task),
        (f"{HABITS}/{habit['id']}", habit),
        (f"{agenda_path}/{activity['id']}", activity),
    ):
        read = await client.get(path, headers=device)
        assert read.status_code == 200, read.text
        assert read.json()["id"] == row["id"]
        assert read.json()["title"] == row["title"]
        assert (await client.get(path, headers=h.owners[1].headers)).status_code == 404

    assert goal["timeframe"] == goal_body["timeframe"]
    edited = await patch(
        client,
        goal_path,
        version(device, goal),
        {"timeframe": {"mode": "continuous"}, "category": "work", "title": None},
    )
    assert edited["timeframe"] == {"mode": "continuous", "date": None}
    assert edited["title"] == goal["title"]
    replay = await client.post(GOALS, headers=device, json=goal_body)
    assert replay.status_code == 200 and replay.json() == edited
    assert (
        await client.post(GOALS, headers=device, json={**goal_body, "category": "work"})
    ).status_code == 409
    pending = (await client.get(AGENDA + "/day?date=2026-11-02", headers=device)).json()
    assert pending["unplanned_tasks"][0]["title"] == task["title"]
    assert pending["unscheduled_habits"][0]["category"] == habit["category"]
    planned = await create(client, agenda_path, owner, planning_payload(task))
    assert planned["task"]["title"] == task["title"] and planned["title"] is None
    completed = await patch(
        client, agenda_path + "/" + planned["id"], device, {"is_completed": True}
    )
    assert completed["task"]["position"] == 3 and completed["task"]["completed_at"]
    assert (await client.get(goal_path, headers=device)).json()["progress_percentage"] == 100
    assert (
        await client.delete(f"{agenda_path}/{activity['id']}", headers=owner)
    ).status_code == 204
    h.db.bind = h.store.bind
    export = (await client.get("/api/v1/profiles/me/export", headers=device)).json()["data"]
    for collection, field, expected in (
        ("goals", "timeframe", edited["timeframe"]),
        ("tasks", "title", task["title"]),
        ("habits", "category", habit["category"]),
    ):
        assert export[collection][0][field] == expected
    stored_activity = next(row for row in export["agenda"] if row["id"] == activity["id"])
    assert stored_activity["archived_at"] and stored_activity["title"] == activity["title"]
    assert (
        stored_activity["goal_id"] == goal["id"]
        and stored_activity["estimated_duration_minutes"] == 25
    )
    assert "Preparar materiales" not in caplog.text
    assert (await client.delete("/api/v1/profiles/me", headers=device)).status_code == 200
    for model, row in ((Goal, goal), (GoalTask, task), (Habit, habit), (AgendaItem, activity)):
        assert h.store.get(model, UUID(row["id"])) is None


async def test_historical_clear_and_agenda_owned_goal_lifecycle(h):
    client, owner = h.client, h.owner.headers
    goal = await create(client, GOALS, owner, goal_payload())
    foreign_goal = await create(client, GOALS, h.owners[1].headers, goal_payload())
    base = AGENDA + "/items"
    body = agenda_payload()
    activity = await create(client, base, owner, body)
    path = f"{base}/{activity['id']}"
    historical = {"content_if_missing": {"title": "Texto antiguo", "goal_id": goal["id"]}}
    rejected = await client.patch(path, headers=owner, json=historical)
    assert rejected.status_code == 403 and "Texto antiguo" not in rejected.text
    await second_device(h)
    assert (
        await client.post(base, headers=owner, json=agenda_payload(goal_id=foreign_goal["id"]))
    ).status_code == 404
    filled = await patch(client, path, owner, historical)
    assert filled["goal_id"] == goal["id"]
    assert (await patch(client, path, owner, historical)) == filled
    assert (await client.post(base, headers=owner, json=body)).json() == filled
    assert (await client.delete(f"{GOALS}/{goal['id']}", headers=owner)).status_code == 204
    assert (await client.get(path, headers=owner)).json()["goal_id"] == goal["id"]
    assert (
        await client.post(base, headers=owner, json=agenda_payload(goal_id=goal["id"]))
    ).status_code == 409
    erased = await patch(client, path, version(owner, filled), {"goal_id": None, "category": None})
    assert erased["cleared_content_fields"] == ["category", "goal_id"]
    stale = {"content_if_missing": {**historical["content_if_missing"], "category": "study"}}
    assert (await patch(client, path, owner, stale)) == erased


async def test_estimate_survives_schedule_replan_and_replacement(h, monkeypatch):
    monkeypatch.setattr(agenda_planning, "utc_now", lambda: NOW)
    client, owner = h.client, h.owner.headers
    await second_device(h)
    base = AGENDA + "/items"
    await create(
        client,
        base,
        owner,
        agenda_payload(
            scheduled_date=DAY, time_zone="UTC", start_time="09:00:00", end_time="11:00:00"
        ),
    )
    goal = await create(client, GOALS, owner, goal_payload())
    tasks = f"{GOALS}/{goal['id']}/tasks"
    task = await create(client, tasks, owner, task_payload(title="TaskContentMarker"))
    other_task = await create(client, tasks, owner, task_payload(title="SecondTask"))
    habit = await create(
        client, HABITS, owner, habit_payload(title="HabitContentMarker", category="work")
    )
    item = await create(
        client,
        base,
        owner,
        planning_payload(task, scheduled_date=DAY, time_zone="UTC", estimated_duration_minutes=17),
    )
    detail = f"{base}/{item['id']}"
    scheduled = await patch(
        client, detail, owner, {"start_time": "09:00:00", "end_time": "10:00:00"}
    )
    assert scheduled["estimated_duration_minutes"] == 17
    assert (
        await client.patch(
            detail, headers=version(owner, scheduled), json={"estimated_duration_minutes": 20}
        )
    ).status_code == 422
    private = await create(
        client,
        base,
        owner,
        agenda_payload(scheduled_date=DAY, title="AgendaContentMarker", category="personal"),
    )
    context = PlanningContext(
        [h.store.get(AgendaItem, UUID(row["id"])) for row in (scheduled, private)],
        [h.store.get(Habit, UUID(habit["id"]))],
        [],
    )
    snapshot = json.dumps(context.snapshot(), default=str)
    assert all(
        key not in snapshot
        for key in (
            "ContentMarker",
            '"title"',
            '"category"',
            '"estimated_duration_minutes"',
            '"cleared_content_fields"',
        )
    )
    result = await preview(h, request_for([scheduled]))
    assert result["status"] == "ready", result
    proposal = result["proposals"][0]
    assert (await apply(h, proposal)).status_code == 201
    replanned = (await client.get(detail, headers=owner)).json()
    assert replanned["estimated_duration_minutes"] == 17
    assert (replanned["start_time"], replanned["end_time"]) == (
        proposal["moves"][0]["start_time"],
        proposal["moves"][0]["end_time"],
    )
    replacement_body = planning_payload(
        other_task,
        scheduled_date=DAY,
        expected_updated_at=version(owner, replanned)["If-Match"].strip('"'),
    )
    replacement = await create(client, detail + "/replace", owner, replacement_body)
    assert replacement["estimated_duration_minutes"] == 17
    assert replacement["task"]["title"] == "SecondTask" and replacement["start_time"] is None
    replaced_path = f"{base}/{replacement['id']}"
    erased = await patch(
        client, replaced_path, version(owner, replacement), {"estimated_duration_minutes": None}
    )
    assert erased["cleared_content_fields"] == ["estimated_duration_minutes"]
    assert (
        await patch(
            client, replaced_path, owner, {"content_if_missing": {"estimated_duration_minutes": 17}}
        )
    ) == erased
    replay = await client.post(detail + "/replace", headers=owner, json=replacement_body)
    assert replay.status_code == 200 and replay.json() == erased


@pytest.mark.parametrize(
    "timeframe",
    [
        {"mode": "date"},
        {"mode": "noDate", "date": "2026-12-18"},
        {"mode": "date", "date": "2026-02-29"},
        {"mode": "date", "date": "2026-12-18T00:00:00Z"},
        {"mode": "date", "date": 0},
        {"mode": "this_week"},
    ],
)
async def test_goal_timeframe_requires_supported_mode_and_civil_date(h, timeframe):
    invalid = await h.client.post(
        GOALS, headers=h.owner.headers, json=goal_payload(timeframe=timeframe)
    )
    assert invalid.status_code == 422
