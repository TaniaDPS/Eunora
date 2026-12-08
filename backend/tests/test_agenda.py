import json
from datetime import UTC, date, datetime, time
from unittest.mock import AsyncMock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import event, func, select
from sqlalchemy.exc import IntegrityError

from app.core.config import settings
from app.core.errors import AppError
from app.main import app
from app.models import AgendaItem, GoalTask, Habit, ProgressEvent
from tests.test_goals import create_goal, create_task
from tests.test_goals import h as h
from tests.test_habits import habit_payload
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/agenda"
DAY = "2026-11-02"


def agenda_payload(**changes):
    return {
        "client_agenda_item_id": str(uuid4()),
        "source_kind": "personal_activity",
        "label_kind": "preset",
        "label_key": "wellbeing.walk.v1",
        "scheduled_date": DAY,
        "time_zone": "America/Santiago",
        **changes,
    }


def planning_payload(task, **changes):
    return agenda_payload(
        source_kind="goal_task", goal_task_id=task["id"], label_kind=None, label_key=None, **changes
    )


async def create(h, body=None):
    response = await h.client.post(
        PATH + "/items", headers=h.owner.headers, json=body or agenda_payload()
    )
    assert response.status_code == 201, response.text
    return response.json()


async def test_activity_crud_replay_movement_completion_and_archive(h):
    body = agenda_payload(start_time="08:00:00", end_time="09:00:00")
    item = await create(h, body)
    url = PATH + "/items/" + item["id"]
    assert (await h.client.get(url, headers=h.owner.headers)).json() == item
    stored = h.store.get(AgendaItem, UUID(item["id"]))
    digest = stored.creation_fingerprint
    assert (await h.client.patch(url, headers=h.owner.headers, json={})).json() == item
    for changes in (
        {"scheduled_date": "2026-11-03", "position": 4},
        {"start_time": None, "end_time": None},
        {"start_time": "10:00:00", "end_time": "11:30:00", "time_zone": "UTC"},
        {"is_completed": True},
        {"is_completed": False},
        {"label_kind": "custom_local", "label_key": None},
        {"label_kind": "preset", "label_key": "another.activity"},
    ):
        changed = await h.client.patch(url, headers=h.owner.headers, json=changes)
        assert changed.status_code == 200, changed.text
        current = changed.json()
        for name, value in changes.items():
            if name == "is_completed":
                assert (current["completed_at"] is not None) == value
            else:
                assert current[name] == value
    assert stored.creation_fingerprint == digest
    for _ in range(2):
        deleted = await h.client.delete(url, headers=h.owner.headers)
        assert deleted.status_code == 204 and deleted.content == b""
    current = (await h.client.get(url, headers=h.owner.headers)).json()
    assert current["archived_at"]
    assert (await h.client.patch(url, headers=h.owner.headers, json={})).status_code == 409
    replay = await h.client.post(PATH + "/items", headers=h.owner.headers, json=body)
    assert replay.status_code == 200 and replay.json() == current
    conflict = await h.client.post(
        PATH + "/items", headers=h.owner.headers, json={**body, "position": 1}
    )
    assert conflict.status_code == 409
    assert (await h.client.get(PATH + "/items", headers=h.owner.headers)).json() == []


@pytest.mark.parametrize(
    "changes",
    [
        {"start_time": "09:00:00"},
        {"end_time": "10:00:00"},
        {"start_time": "09:00:00", "end_time": "09:00:00"},
        {"start_time": "23:00:00", "end_time": "01:00:00"},
        {"start_time": "08:00:00Z", "end_time": "09:00:00Z"},
        {"start_time": "08:00:00-03:00", "end_time": "09:00:00-03:00"},
        {"time_zone": "Mars/Olympus"},
        {"time_zone": "../UTC"},
        {"position": -1},
        {"position": True},
        {"position": 2147483648},
        {"scheduled_date": None},
        {"time_zone": None},
        {"label_key": "Personal text!"},
        {"label_kind": None},
        {"source_kind": "habit"},
        {"source_kind": "goal_task"},
        {"goal_task_id": str(uuid4())},
        {"label_kind": "custom_local"},
    ],
)
async def test_invalid_configuration_is_atomic(h, changes):
    response = await h.client.post(
        PATH + "/items", headers=h.owner.headers, json=agenda_payload(**changes)
    )
    assert response.status_code == 422, response.text
    assert h.store.scalar(select(func.count()).select_from(AgendaItem)) == 0


@pytest.mark.parametrize(
    "changes",
    [
        {"start_time": "08:00:00"},
        {"end_time": None},
        {"start_time": "23:00:00", "end_time": "01:00:00", "is_completed": True},
        {"label_kind": "custom_local", "position": 8},
        {"scheduled_date": None},
        {"time_zone": None},
        {"position": None},
        {"is_completed": None},
        {"label_kind": None},
        {"source_kind": "goal_task"},
        {"goal_task_id": str(uuid4())},
    ],
)
async def test_invalid_patch_does_not_mutate_any_field(h, changes):
    item = await create(h)
    url = PATH + "/items/" + item["id"]
    response = await h.client.patch(url, headers=h.owner.headers, json=changes)
    assert response.status_code == 422
    assert (await h.client.get(url, headers=h.owner.headers)).json() == item
    assert not h.store.dirty


@pytest.mark.parametrize(
    "field",
    [
        "notes",
        "description",
        "location",
        "profile_id",
        "id",
        "completed_at",
        "archived_at",
        "creation_fingerprint",
        "created_at",
        "updated_at",
    ],
)
async def test_private_and_internal_fields_rejected_without_echo(h, field, caplog):
    item = await create(h)
    marker = "PRIVATE_AGENDA_VALUE"
    for method, path, body in (
        ("POST", PATH + "/items", agenda_payload(**{field: marker})),
        ("PATCH", PATH + "/items/" + item["id"], {field: marker}),
    ):
        response = await h.client.request(method, path, headers=h.owner.headers, json=body)
        assert response.status_code == 422 and marker not in response.text
    assert marker not in caplog.text


async def test_pagination_filters_sorting_and_owner_isolation(h):
    morning = await create(h, agenda_payload(start_time="08:00:00", end_time="09:00:00"))
    afternoon = await create(h, agenda_payload(start_time="14:00:00", end_time="15:00:00"))
    no_time = await create(h)
    other_day = await create(h, agenda_payload(scheduled_date="2026-11-03"))
    await h.client.patch(
        PATH + "/items/" + morning["id"], headers=h.owner.headers, json={"is_completed": True}
    )
    for params, expected in (
        ({"scheduled": True}, [morning, afternoon]),
        ({"scheduled": False, "date": DAY}, [no_time]),
        ({"completed": True}, [morning]),
        ({"completed": False}, [afternoon, no_time, other_day]),
        ({"source_kind": "goal_task"}, []),
        ({"source_kind": "personal_activity", "limit": 1, "offset": 1}, [afternoon]),
    ):
        response = await h.client.get(PATH + "/items", headers=h.owner.headers, params=params)
        assert response.status_code == 200, response.text
        assert [i["id"] for i in response.json()] == [i["id"] for i in expected]
        assert int(response.headers["X-Total-Count"]) == (4 if "limit" in params else len(expected))
    assert (await h.client.get(PATH + "/items", headers=h.owners[1].headers)).json() == []
    for method in ("GET", "PATCH", "DELETE"):
        responses = [
            await h.client.request(
                method,
                PATH + "/items/" + item_id,
                headers=h.owners[1].headers,
                **({"json": {}} if method == "PATCH" else {}),
            )
            for item_id in (morning["id"], str(uuid4()))
        ]
        assert [r.status_code for r in responses] == [404, 404]
        assert responses[0].json() == responses[1].json()


async def test_task_planning_authoritative_completion_and_archive(h):
    goal = await create_goal(h)
    task = await create_task(h, goal)
    body = planning_payload(task)
    item = await create(h, body)
    url = PATH + "/items/" + item["id"]
    task_url = f"/api/v1/goals/{goal['id']}/tasks/{task['id']}"
    duplicate = await h.client.post(
        PATH + "/items", headers=h.owner.headers, json=planning_payload(task)
    )
    assert duplicate.status_code == 409
    for value in (True, False):
        result = await h.client.patch(url, headers=h.owner.headers, json={"is_completed": value})
        assert result.status_code == 200, result.text
        assert (result.json()["completed_at"] is not None) == value
        original = (await h.client.get(task_url, headers=h.owner.headers)).json()
        assert original == result.json()["task"]
        assert original["completed_at"] == result.json()["completed_at"]
    await h.client.patch(task_url, headers=h.owner.headers, json={"is_completed": True})
    assert (await h.client.get(url, headers=h.owner.headers)).json()["completed_at"]
    listed = await h.client.get(
        PATH + "/items", headers=h.owner.headers, params={"completed": True}
    )
    assert listed.json()[0]["completed_at"]
    assert (
        await h.client.patch(url, headers=h.owner.headers, json={"label_kind": None})
    ).status_code == 422
    assert (await h.client.delete(url, headers=h.owner.headers)).status_code == 204
    assert (await h.client.get(task_url, headers=h.owner.headers)).json()["archived_at"] is None
    replacement = await create(h, planning_payload(task))
    assert replacement["id"] != item["id"]
    assert replacement["completed_at"]
    replay = await h.client.post(PATH + "/items", headers=h.owner.headers, json=body)
    assert replay.status_code == 200 and replay.json()["archived_at"]


@pytest.mark.parametrize("entry_point", ["agenda", "task"])
async def test_linked_task_transitions_record_once_across_both_endpoints(h, entry_point):
    goal = await create_goal(h)
    task = await create_task(h, goal)
    item = await create(h, planning_payload(task))
    agenda_url = PATH + "/items/" + item["id"]
    task_url = f"/api/v1/goals/{goal['id']}/tasks/{task['id']}"
    url, other_url = (agenda_url, task_url) if entry_point == "agenda" else (task_url, agenda_url)

    for body, expected_states in (
        ({}, []),
        ({"is_completed": False}, []),
        ({"is_completed": True}, [True]),
        ({"is_completed": True}, [True]),
        ({}, [True]),
        ({"is_completed": False}, [True, False]),
        ({"is_completed": False}, [True, False]),
        ({}, [True, False]),
    ):
        response = await h.client.patch(url, headers=h.owner.headers, json=body)
        assert response.status_code == 200, response.text
        events = list(h.store.scalars(select(ProgressEvent).order_by(ProgressEvent.occurred_at)))
        assert [event.is_completed for event in events] == expected_states
        for progress in events:
            assert progress.profile_id == h.owner.profile_id
            assert progress.goal_id == UUID(goal["id"])
            assert progress.task_id == UUID(task["id"])
        if response.json()["completed_at"] is not None:
            assert events[0].occurred_at.replace(tzinfo=UTC) == datetime.fromisoformat(
                response.json()["completed_at"]
            ).replace(tzinfo=UTC)
        # Replaying the state through the other entry point must also be a no-op.
        repeat = await h.client.patch(
            other_url,
            headers=h.owner.headers,
            json={"is_completed": response.json()["completed_at"] is not None},
        )
        assert repeat.status_code == 200
        assert h.store.scalar(select(func.count()).select_from(ProgressEvent)) == len(events)


async def test_independent_agenda_completion_never_creates_task_progress(h):
    item = await create(h)
    for body in ({}, {"is_completed": True}, {"is_completed": False}):
        result = await h.client.patch(
            PATH + "/items/" + item["id"], headers=h.owner.headers, json=body
        )
        assert result.status_code == 200
    assert h.store.scalar(select(func.count()).select_from(ProgressEvent)) == 0


async def test_unavailable_task_links_and_archived_sources(h):
    goal = await create_goal(h)
    task = await create_task(h, goal)
    results = []
    for task_id in (task["id"], str(uuid4())):
        results.append(
            await h.client.post(
                PATH + "/items", headers=h.owners[1].headers, json=planning_payload({"id": task_id})
            )
        )
    assert [r.status_code for r in results] == [404, 404]
    assert results[0].json() == results[1].json()
    for archive_task in (True, False):
        goal = await create_goal(h)
        task = await create_task(h, goal)
        item = await create(h, planning_payload(task))
        url = f"/api/v1/goals/{goal['id']}"
        if archive_task:
            url += "/tasks/" + task["id"]
        assert (await h.client.delete(url, headers=h.owner.headers)).status_code == 204
        assert (
            await h.client.post(
                PATH + "/items", headers=h.owner.headers, json=planning_payload(task)
            )
        ).status_code == 409
        assert (
            await h.client.patch(
                PATH + "/items/" + item["id"], headers=h.owner.headers, json={"is_completed": True}
            )
        ).status_code == 409
    assert (await h.client.get(PATH + "/items", headers=h.owner.headers)).json() == []


async def seed_calendar(h):
    goal = await create_goal(h)
    backlog = await create_task(h, goal)
    planned = await create_task(h, goal)
    await create(h, planning_payload(planned, start_time="09:00:00", end_time="09:30:00"))
    morning = await create(h, agenda_payload(start_time="07:00:00", end_time="08:00:00"))
    late = await create(h, agenda_payload(position=9))
    early = await create(h, agenda_payload(position=1))
    for config in (
        {"scheduled_time": "10:00:00"},
        {},
        {"frequency_type": "specific_days", "days_of_week": [2]},
        {"frequency_type": "specific_days", "days_of_week": [1], "scheduled_time": "06:00:00"},
        {"frequency_type": "times_per_week", "times_per_week": 3},
        {"frequency_type": "times_per_week", "times_per_week": 2, "scheduled_time": "11:00:00"},
        {"is_active": False},
    ):
        habit = (
            await h.client.post(
                "/api/v1/habits", headers=h.owner.headers, json=habit_payload(**config)
            )
        ).json()
        if config.get("times_per_week") == 3:
            for day in (DAY, "2026-11-01"):
                response = await h.client.post(
                    f"/api/v1/habits/{habit['id']}/completions",
                    headers=h.owner.headers,
                    json={"client_completion_id": str(uuid4()), "completed_on": day},
                )
                assert response.status_code == 201
    return backlog, morning, early, late


async def test_day_range_projection_order_progress_limits_and_query_count(h):
    backlog, morning, early, late = await seed_calendar(h)
    count = 0

    def observe(*args):
        nonlocal count
        if args[2].lstrip().upper().startswith("SELECT"):
            count += 1

    event.listen(h.store.bind, "before_cursor_execute", observe)
    try:
        response = await h.client.get(PATH + "/day", headers=h.owner.headers, params={"date": DAY})
        day_count = count
        count = 0
        ranged = await h.client.get(
            PATH + "/range", headers=h.owner.headers, params={"from": DAY, "to": "2026-12-02"}
        )
        range_count = count
    finally:
        event.remove(h.store.bind, "before_cursor_execute", observe)
    assert response.status_code == ranged.status_code == 200
    day = response.json()
    assert day["scheduled_items"][0]["id"] == morning["id"]
    assert [i["id"] for i in day["unscheduled_items"]] == [early["id"], late["id"]]
    assert [i["id"] for i in day["unplanned_tasks"]] == [backlog["id"]]
    assert [i["scheduled_time"] for i in day["scheduled_habits"]] == [
        "06:00:00",
        "10:00:00",
        "11:00:00",
    ]
    assert len(day["unscheduled_habits"]) == 1
    assert day["flexible_habits"][0]["completed_on_date"]
    assert day["flexible_habits"][0]["completed_this_week"] == 1
    assert day["flexible_habits"][0]["target_this_week"] == 3
    assert len(ranged.json()["days"]) == 31
    assert ranged.json()["days"][0] == day
    assert ranged.json()["days"][-1]["date"] == "2026-12-02"
    assert day_count == range_count <= 7
    single = await h.client.get(
        PATH + "/range", headers=h.owner.headers, params={"from": DAY, "to": DAY}
    )
    assert single.json()["days"] == [day]
    assert h.store.scalar(select(func.count()).select_from(Habit)) == 7
    for end in ("2026-11-01", "2026-12-03"):
        assert (
            await h.client.get(
                PATH + "/range", headers=h.owner.headers, params={"from": DAY, "to": end}
            )
        ).status_code == 422
    foreign = (
        await h.client.get(PATH + "/day", headers=h.owners[1].headers, params={"date": DAY})
    ).json()
    assert all(total == 0 for total in foreign["totals"].values())


async def test_unscheduled_sections_have_independent_pages_and_totals(h):
    await seed_calendar(h)
    for offset in (0, 1):
        response = await h.client.get(
            PATH + "/unscheduled",
            headers=h.owner.headers,
            params={"date": DAY, "limit": 1, "offset": offset},
        )
        assert response.status_code == 200
        result = response.json()
        assert result["date"] == DAY and result["offset"] == offset and result["limit"] == 1
        assert result["totals"]["unscheduled_items"] == 2
        assert result["scheduled_items"] == result["scheduled_habits"] == []
        for section in result["totals"]:
            assert len(result[section]) <= 1
    assert (await h.client.get(PATH + "/unscheduled", headers=h.owner.headers)).status_code == 200


async def test_client_uuid_per_owner_database_constraints_and_cascade(h):
    body = agenda_payload()
    item = await create(h, body)
    other = await h.client.post(PATH + "/items", headers=h.owners[1].headers, json=body)
    assert other.status_code == 201 and other.json()["id"] != item["id"]
    goal = await create_goal(h)
    task = await create_task(h, goal)
    planned = await create(h, planning_payload(task))
    values = dict(
        profile_id=h.owner.profile_id,
        client_agenda_item_id=uuid4(),
        source_kind="goal_task",
        goal_task_id=UUID(task["id"]),
        scheduled_date=date.fromisoformat(DAY),
        time_zone="UTC",
        position=0,
        creation_fingerprint="0" * 64,
    )
    for changes in (
        {},
        {"archived_at": datetime.now(UTC), "profile_id": h.owners[1].profile_id},
        {"archived_at": datetime.now(UTC), "label_kind": "custom_local"},
        {"archived_at": datetime.now(UTC), "position": -1},
        {"archived_at": datetime.now(UTC), "start_time": time(8)},
    ):
        h.store.add(AgendaItem(**{**values, **changes}))
        with pytest.raises(IntegrityError):
            h.store.commit()
        h.store.rollback()
    assert (
        await h.client.delete("/api/v1/profiles/me", headers=h.owner.headers)
    ).status_code == 200
    assert h.store.get(AgendaItem, UUID(item["id"])) is None
    assert h.store.get(AgendaItem, UUID(planned["id"])) is None
    assert h.store.get(GoalTask, UUID(task["id"])) is None
    assert h.store.get(AgendaItem, UUID(other.json()["id"])) is not None


def test_openapi_agenda_contract():
    schema = app.openapi()
    operations = [
        op
        for p, ops in schema["paths"].items()
        if p.startswith(PATH)
        for op in ops.values()
        if "agenda" in op.get("tags", [])
    ]
    assert len(operations) == 9
    for op in operations:
        assert op["security"] == [{"HTTPBearer": []}]
        assert {"401", "422"} <= op["responses"].keys()
    for method in ("post", "patch", "delete"):
        path = PATH + ("/items" if method == "post" else "/items/{agenda_item_id}")
        assert {"404", "409", "429", "503"} <= schema["paths"][path][method]["responses"].keys()
    assert {"200", "201"} <= schema["paths"][PATH + "/items"]["post"]["responses"].keys()
    assert (
        "content"
        not in schema["paths"][PATH + "/items/{agenda_item_id}"]["delete"]["responses"]["204"]
    )
    components = schema["components"]["schemas"]
    for name in ("AgendaCreate", "AgendaReplacement", "AgendaPatch", "AgendaRead"):
        component = components[name]
        assert component["additionalProperties"] is False
        assert not {"profile_id", "creation_fingerprint", "notes"} & component["properties"].keys()
        assert ("title" in component["properties"]) == (name != "AgendaReplacement")
        assert "estimated_duration_minutes" in component["properties"]
    for prop in ("scheduled_date", "time_zone", "position", "is_completed", "label_kind"):
        assert "null" not in json.dumps(components["AgendaPatch"]["properties"][prop])
    for prop in ("start_time", "end_time"):
        ref = components["AgendaCreate"]["properties"][prop]["anyOf"][0]["$ref"]
        local_time = components[ref.rsplit("/", 1)[-1]]
        import re

        assert re.fullmatch(local_time["pattern"], "08:00:00")
        assert not re.fullmatch(local_time["pattern"], "08:00:00-03:00")
    for prop in ("id", "completed_at", "archived_at", "created_at", "updated_at", "task"):
        assert components["AgendaRead"]["properties"][prop]["readOnly"]


@pytest.mark.parametrize("status", [429, 503])
async def test_agenda_write_rate_limit_scope_errors_and_no_mutation(h, monkeypatch, status):
    item = await create(h)
    url = PATH + "/items/" + item["id"]
    before = (await h.client.get(url, headers=h.owner.headers)).json()
    monkeypatch.setattr(settings, "rate_limit_enabled", True)
    limiter = AsyncMock(
        side_effect=AppError(
            status,
            "rate_limit_exceeded" if status == 429 else "rate_limit_unavailable",
            "Request protection unavailable",
            headers={"Retry-After": "60"} if status == 429 else None,
        )
    )
    monkeypatch.setattr("app.api.rate_limits.enforce_rate_limit", limiter)
    for method, path, body in (
        ("POST", PATH + "/items", agenda_payload()),
        ("PATCH", url, {"is_completed": True}),
        ("DELETE", url, None),
    ):
        response = await h.client.request(
            method, path, headers=h.owner.headers, **({"json": body} if body is not None else {})
        )
        assert response.status_code == status
        if status == 429:
            assert response.headers["Retry-After"] == "60"
        assert limiter.call_args.kwargs == {
            "scope": "agenda-write",
            "subject": f"profile:{h.owner.profile_id}",
            "max_requests": 240,
            "window_seconds": 3600,
        }
    assert (await h.client.get(url, headers=h.owner.headers)).json() == before
    assert h.store.scalar(select(func.count()).select_from(AgendaItem)) == 1


async def test_replace_task_planning_is_atomic_idempotent_and_preserves_origin(h):
    old_goal = await create_goal(h)
    old_task = await create_task(h, old_goal)
    new_goal = await create_goal(h)
    new_task = await create_task(h, new_goal)
    old = await create(h, planning_payload(old_task, start_time="08:35:00", end_time="09:05:00"))
    old_url = PATH + "/items/" + old["id"]
    marked = await h.client.patch(old_url, headers=h.owner.headers, json={"is_completed": True})
    assert marked.status_code == 200
    original = marked.json()
    stamp = datetime.fromisoformat(original["updated_at"])
    if stamp.tzinfo is None:
        stamp = stamp.replace(tzinfo=UTC)
    body = planning_payload(
        new_task,
        start_time="08:35:00",
        end_time="09:05:00",
        expected_updated_at=stamp.isoformat(),
    )
    # A duplicate target is rejected without archiving the original.
    duplicate = await create(h, planning_payload(new_task))
    rejected = await h.client.post(old_url + "/replace", headers=h.owner.headers, json=body)
    assert rejected.status_code == 409, rejected.text
    assert (await h.client.get(old_url, headers=h.owner.headers)).json()["archived_at"] is None
    await h.client.delete(PATH + "/items/" + duplicate["id"], headers=h.owner.headers)
    # A stale version cannot replace the original either.
    rejected = await h.client.post(
        old_url + "/replace",
        headers=h.owner.headers,
        json={**body, "expected_updated_at": "2000-01-01T00:00:00Z"},
    )
    assert rejected.status_code == 409
    result = await h.client.post(old_url + "/replace", headers=h.owner.headers, json=body)
    assert result.status_code == 201, result.text
    replacement = result.json()
    assert replacement["id"] != old["id"]
    assert replacement["goal_task_id"] == new_task["id"]
    assert replacement["completed_at"] is None
    assert replacement["start_time"] == old["start_time"]
    assert replacement["end_time"] == old["end_time"]
    original = (await h.client.get(old_url, headers=h.owner.headers)).json()
    assert original["archived_at"] is not None and original["completed_at"] is not None
    replay = await h.client.post(old_url + "/replace", headers=h.owner.headers, json=body)
    assert replay.status_code == 200 and replay.json()["id"] == replacement["id"]
    rows = (await h.client.get(PATH + "/items", headers=h.owner.headers)).json()
    assert [row["id"] for row in rows] == [replacement["id"]]
    assert h.store.get(GoalTask, UUID(old_task["id"])).completed_at is not None
    assert h.store.get(GoalTask, UUID(new_task["id"])).completed_at is None


async def test_replace_rejects_foreign_task_without_mutating_original(h):
    old_goal = await create_goal(h)
    old_task = await create_task(h, old_goal)
    old = await create(h, planning_payload(old_task))
    other = h.owners[1]
    from types import SimpleNamespace

    other_h = SimpleNamespace(client=h.client, owner=other)
    other_goal = await create_goal(other_h)
    other_task = await create_task(other_h, other_goal)
    stamp = datetime.fromisoformat(old["updated_at"])
    if stamp.tzinfo is None:
        stamp = stamp.replace(tzinfo=UTC)
    url = PATH + "/items/" + old["id"]
    rejected = await h.client.post(
        url + "/replace",
        headers=h.owner.headers,
        json=planning_payload(other_task, expected_updated_at=stamp.isoformat()),
    )
    assert rejected.status_code == 404
    assert (await h.client.get(url, headers=h.owner.headers)).json()["archived_at"] is None
