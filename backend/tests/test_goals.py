import hashlib
import json
from datetime import UTC, datetime
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from app.main import app
from app.models import Goal, GoalTask, Habit, HabitCompletion
from tests.test_habits import habit_payload
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/goals"


def goal_payload(**changes):
    return {
        "client_goal_id": str(uuid4()),
        "label_kind": "preset",
        "label_key": "wellbeing.learn.v1",
        **changes,
    }


def task_payload(**changes):
    return {"client_task_id": str(uuid4()), "label_kind": "custom_local", "position": 0, **changes}


@pytest.fixture
def h(owners_client):
    return SimpleNamespace(**vars(owners_client), owner=owners_client.owners[0])


async def create_goal(h, body=None):
    response = await h.client.post(PATH, headers=h.owner.headers, json=body or goal_payload())
    assert response.status_code == 201, response.text
    return response.json()


async def create_task(h, goal, body=None):
    response = await h.client.post(
        f"{PATH}/{goal['id']}/tasks", headers=h.owner.headers, json=body or task_payload()
    )
    assert response.status_code == 201, response.text
    return response.json()


async def test_goal_create_read_idempotency_original_fingerprint_complete_reopen_archive(h):
    body = goal_payload()
    goal = await create_goal(h, body)
    url = f"{PATH}/{goal['id']}"
    assert goal["completed_at"] is None and goal["archived_at"] is None
    assert (goal["total_tasks"], goal["completed_tasks"], goal["progress_percentage"]) == (0, 0, 0)
    assert (await h.client.get(url, headers=h.owner.headers)).json() == goal
    assert (await h.client.post(PATH, headers=h.owner.headers, json=body)).json() == goal
    for _ in range(2):
        marked = (
            await h.client.patch(url, headers=h.owner.headers, json={"is_completed": True})
        ).json()
        if _ == 0:
            timestamp = marked["completed_at"]
        assert marked["completed_at"] == timestamp
    assert (await h.client.patch(url, headers=h.owner.headers, json={})).json() == marked
    reopened = await h.client.patch(url, headers=h.owner.headers, json={"is_completed": False})
    assert reopened.status_code == 200 and reopened.json()["completed_at"] is None
    edited = await h.client.patch(
        url, headers=h.owner.headers, json={"label_kind": "custom_local", "label_key": None}
    )
    assert edited.status_code == 200
    for _ in range(2):
        archived = await h.client.delete(url, headers=h.owner.headers)
        assert archived.status_code == 204 and not archived.content
    detail = (await h.client.get(url, headers=h.owner.headers)).json()
    replay = await h.client.post(PATH, headers=h.owner.headers, json=body)
    assert replay.status_code == 200 and replay.json() == detail
    assert (
        await h.client.post(
            PATH, headers=h.owner.headers, json={**body, "label_key": "another.key"}
        )
    ).status_code == 409
    assert (await h.client.patch(url, headers=h.owner.headers, json={})).status_code == 409
    assert (await h.client.get(PATH, headers=h.owner.headers)).json() == []


async def test_goal_filters_pagination_stable_order_and_owner(h):
    items = [await create_goal(h) for _ in range(4)]
    await h.client.patch(
        f"{PATH}/{items[0]['id']}", headers=h.owner.headers, json={"is_completed": True}
    )
    await h.client.delete(f"{PATH}/{items[3]['id']}", headers=h.owner.headers)
    stored = list(
        h.store.scalars(
            select(Goal)
            .where(Goal.archived_at.is_(None))
            .order_by(Goal.created_at.desc(), Goal.id.desc())
        )
    )
    page = await h.client.get(PATH, headers=h.owner.headers, params={"limit": 1, "offset": 1})
    assert [x["id"] for x in page.json()] == [str(stored[1].id)]
    assert page.headers["X-Total-Count"] == "3"
    assert page.headers["X-Limit"] == "1" and page.headers["X-Offset"] == "1"
    for state, count in (("active", 2), ("completed", 1), ("all", 3)):
        result = await h.client.get(PATH, headers=h.owner.headers, params={"state": state})
        assert len(result.json()) == count
    assert (await h.client.get(PATH, headers=h.owners[1].headers)).json() == []
    for params in ({"state": "archived"}, {"limit": 0}, {"limit": 101}, {"offset": -1}):
        assert (await h.client.get(PATH, headers=h.owner.headers, params=params)).status_code == 422


async def test_task_replay_order_move_mark_unmark_archive_and_no_goal_autocomplete(h):
    goal = await create_goal(h)
    path = f"{PATH}/{goal['id']}/tasks"
    body = task_payload(position=2)
    first = await create_task(h, goal, body)
    second = await create_task(h, goal, task_payload(position=1))
    third = await create_task(h, goal, task_payload(position=1))
    # Force an actual created_at tie to exercise the UUID tiebreaker.
    h.store.query(GoalTask).filter(GoalTask.id.in_([UUID(second["id"]), UUID(third["id"])])).update(
        {GoalTask.created_at: datetime(2026, 10, 30, tzinfo=UTC)}, synchronize_session=False
    )
    h.store.commit()
    h.store.expire_all()
    ordered = list(
        h.store.scalars(
            select(GoalTask).order_by(GoalTask.position, GoalTask.created_at, GoalTask.id)
        )
    )
    page = await h.client.get(path, headers=h.owner.headers, params={"limit": 2})
    assert [x["id"] for x in page.json()] == [str(t.id) for t in ordered[:2]]
    assert page.headers["X-Total-Count"] == "3"
    url = path + "/" + first["id"]
    assert (await h.client.get(url, headers=h.owner.headers)).json()["id"] == first["id"]
    edit = await h.client.patch(
        url,
        headers=h.owner.headers,
        json={"position": 0, "label_kind": "preset", "label_key": "task.read"},
    )
    assert edit.status_code == 200
    for item in (first, second, third):
        target = path + "/" + item["id"]
        done = (
            await h.client.patch(target, headers=h.owner.headers, json={"is_completed": True})
        ).json()
        repeat = await h.client.patch(target, headers=h.owner.headers, json={"is_completed": True})
        assert repeat.json() == done
    progress = (await h.client.get(f"{PATH}/{goal['id']}", headers=h.owner.headers)).json()
    assert progress["progress_percentage"] == 100 and progress["completed_at"] is None
    unmark = await h.client.patch(url, headers=h.owner.headers, json={"is_completed": False})
    assert unmark.json()["completed_at"] is None
    assert (
        await h.client.patch(url, headers=h.owner.headers, json={"is_completed": False})
    ).json() == unmark.json()
    for _ in range(2):
        assert (await h.client.delete(url, headers=h.owner.headers)).status_code == 204
    archived = (await h.client.get(url, headers=h.owner.headers)).json()
    replay = await h.client.post(path, headers=h.owner.headers, json=body)
    assert replay.status_code == 200 and replay.json() == archived
    assert (await h.client.patch(url, headers=h.owner.headers, json={})).status_code == 409
    assert (
        await h.client.post(path, headers=h.owner.headers, json={**body, "position": 3})
    ).status_code == 409
    another = await create_goal(h)
    assert (
        await h.client.post(f"{PATH}/{another['id']}/tasks", headers=h.owner.headers, json=body)
    ).status_code == 409
    assert len((await h.client.get(path, headers=h.owner.headers)).json()) == 2
    progress = (await h.client.get(f"{PATH}/{goal['id']}", headers=h.owner.headers)).json()
    assert (progress["total_tasks"], progress["completed_tasks"]) == (2, 2)


@pytest.mark.parametrize(
    "total,done,percent", [(0, 0, 0), (1, 0, 0), (1, 1, 100), (3, 1, 33), (3, 2, 67), (8, 1, 13)]
)
async def test_progress_rounds_half_up_excludes_archived_and_batches_without_n_plus_one(
    h, total, done, percent
):
    goal = await create_goal(h)
    for i in range(total):
        h.store.add(
            GoalTask(
                profile_id=h.owner.profile_id,
                goal_id=UUID(goal["id"]),
                client_task_id=uuid4(),
                creation_fingerprint="0" * 64,
                label_kind="custom_local",
                position=i,
                completed_at=datetime.now(UTC) if i < done else None,
            )
        )
    h.store.add(
        GoalTask(
            profile_id=h.owner.profile_id,
            goal_id=UUID(goal["id"]),
            client_task_id=uuid4(),
            creation_fingerprint="0" * 64,
            label_kind="custom_local",
            position=0,
            completed_at=datetime.now(UTC),
            archived_at=datetime.now(UTC),
        )
    )
    h.store.commit()
    detail = (await h.client.get(f"{PATH}/{goal['id']}", headers=h.owner.headers)).json()
    assert (detail["total_tasks"], detail["completed_tasks"], detail["progress_percentage"]) == (
        total,
        done,
        percent,
    )
    h.db.execute.reset_mock()
    listed = await h.client.get(PATH, headers=h.owner.headers)
    assert listed.json() == [detail]
    assert h.db.execute.await_count == 1  # one aggregate for the whole page
    for _ in range(3):
        await create_goal(h)
    h.db.execute.reset_mock()
    assert len((await h.client.get(PATH, headers=h.owner.headers)).json()) == 4
    assert h.db.execute.await_count == 1


@pytest.mark.parametrize(
    "field",
    [
        "description",
        "personal_text",
        "notes",
        "profile_id",
        "completed_at",
        "archived_at",
        "created_at",
        "updated_at",
        "progress_percentage",
        "total_tasks",
        "completed_tasks",
        "id",
    ],
)
async def test_personal_and_internal_fields_rejected_without_echo_or_logging(h, field, caplog):
    goal = await create_goal(h)
    task = await create_task(h, goal)
    marker = "PRIVATE_GOAL_CONTENT_MUST_NOT_ECHO"
    for method, url, body in (
        ("POST", PATH, goal_payload()),
        ("PATCH", f"{PATH}/{goal['id']}", {}),
        ("POST", f"{PATH}/{goal['id']}/tasks", task_payload()),
        ("PATCH", f"{PATH}/{goal['id']}/tasks/{task['id']}", {}),
    ):
        response = await h.client.request(
            method, url, headers=h.owner.headers, json={**body, field: marker}
        )
        assert response.status_code == 422
        assert marker not in response.text
    assert marker not in caplog.text


@pytest.mark.parametrize(
    "changes",
    [
        {"label_kind": "preset", "label_key": None},
        {"label_kind": "custom_local", "label_key": "task.read"},
        {"label_kind": None},
        {"label_kind": "other"},
        {"label_key": "a" * 65},
        {"label_key": "Read my private notes"},
        {"label_key": ""},
    ],
)
async def test_label_validation_on_goal_and_task_creation(h, changes):
    goal = await create_goal(h)
    for path, body in ((PATH, goal_payload()), (f"{PATH}/{goal['id']}/tasks", task_payload())):
        assert (
            await h.client.post(path, headers=h.owner.headers, json={**body, **changes})
        ).status_code == 422


@pytest.mark.parametrize(
    "patch",
    [
        {"label_kind": None},
        {"is_completed": None},
        {"is_completed": "true"},
        {"label_key": None},
        {"label_kind": "custom_local"},
    ],
)
async def test_invalid_goal_patch_validates_before_orm_mutation(h, patch):
    goal = await create_goal(h)
    url = f"{PATH}/{goal['id']}"
    response = await h.client.patch(url, headers=h.owner.headers, json=patch)
    assert response.status_code == 422
    assert (await h.client.get(url, headers=h.owner.headers)).json() == goal
    assert not h.store.dirty


@pytest.mark.parametrize("position", [-1, True, "1", 1.5, 2_147_483_648, None])
async def test_task_position_strict_bounds_on_create_and_patch(h, position):
    goal = await create_goal(h)
    task = await create_task(h, goal)
    path = f"{PATH}/{goal['id']}/tasks"
    assert (
        await h.client.post(path, headers=h.owner.headers, json=task_payload(position=position))
    ).status_code == 422
    assert (
        await h.client.patch(
            path + "/" + task["id"],
            headers=h.owner.headers,
            json={"position": position, "is_completed": True},
        )
    ).status_code == 422
    assert (await h.client.get(path + "/" + task["id"], headers=h.owner.headers)).json() == task


@pytest.mark.parametrize(
    "method,kind",
    [
        ("GET", "goal"),
        ("PATCH", "goal"),
        ("DELETE", "goal"),
        ("GET", "tasks"),
        ("POST", "tasks"),
        ("GET", "task"),
        ("PATCH", "task"),
        ("DELETE", "task"),
    ],
)
async def test_foreign_missing_goal_and_task_are_identical_404(h, method, kind):
    goal = await create_goal(h)
    task = await create_task(h, goal)
    suffix = "" if kind == "goal" else "/tasks" + ("/" + task["id"] if kind == "task" else "")
    body = task_payload() if method == "POST" else {}
    responses = [
        await h.client.request(
            method, f"{PATH}/{gid}{suffix}", headers=h.owners[1].headers, json=body
        )
        for gid in (goal["id"], str(uuid4()))
    ]
    assert [r.status_code for r in responses] == [404, 404]
    assert responses[0].json() == responses[1].json()
    if kind == "task":
        own_goal = await create_goal(h)
        mismatched = [
            await h.client.request(
                method, f"{PATH}/{own_goal['id']}/tasks/{tid}", headers=h.owner.headers, json={}
            )
            for tid in (task["id"], str(uuid4()))
        ]
        assert [r.status_code for r in mismatched] == [404, 404]
        assert mismatched[0].json() == mismatched[1].json()


async def test_archive_freezes_tasks_keeps_history_and_exact_replays(h):
    body = goal_payload()
    goal = await create_goal(h, body)
    t_body = task_payload()
    task = await create_task(h, goal, t_body)
    path = f"{PATH}/{goal['id']}"
    await h.client.patch(
        path + "/tasks/" + task["id"], headers=h.owner.headers, json={"is_completed": True}
    )
    await h.client.delete(path, headers=h.owner.headers)
    assert (
        await h.client.post(path + "/tasks", headers=h.owner.headers, json=task_payload())
    ).status_code == 409
    replay = await h.client.post(path + "/tasks", headers=h.owner.headers, json=t_body)
    assert replay.status_code == 200 and replay.json()["completed_at"] is not None
    for method in ("PATCH", "DELETE"):
        assert (
            await h.client.request(
                method, path + "/tasks/" + task["id"], headers=h.owner.headers, json={}
            )
        ).status_code == 409
    assert len((await h.client.get(path + "/tasks", headers=h.owner.headers)).json()) == 1
    detail = (await h.client.get(path, headers=h.owner.headers)).json()
    assert detail["total_tasks"] == detail["completed_tasks"] == 1


async def test_habit_relation_ownership_detach_history_and_legacy_fingerprint(h):
    goal = await create_goal(h)
    gid = goal["id"]
    body = habit_payload()
    habit = (await h.client.post("/api/v1/habits", headers=h.owner.headers, json=body)).json()
    url = "/api/v1/habits/" + habit["id"]
    stored = h.store.get(Habit, UUID(habit["id"]))
    # Genuine pre-BE-S24 canonical fingerprint, with no goal_id key.
    from app.schemas.habits import HabitCreate

    canonical = json.dumps(
        HabitCreate.model_validate(body).model_dump(
            mode="json", exclude={"client_habit_id", "goal_id", "title", "category"}
        ),
        sort_keys=True,
        separators=(",", ":"),
    )
    assert stored.creation_fingerprint == hashlib.sha256(canonical.encode()).hexdigest()
    saved = await h.client.post(
        url + "/completions",
        headers=h.owner.headers,
        json={"client_completion_id": str(uuid4()), "completed_on": "2020-01-01"},
    )
    assert saved.status_code == 201
    linked = await h.client.patch(url, headers=h.owner.headers, json={"goal_id": gid})
    assert linked.status_code == 200 and linked.json()["goal_id"] == gid
    for new_body in (body, {**body, "goal_id": None}):
        replay = await h.client.post("/api/v1/habits", headers=h.owner.headers, json=new_body)
        assert replay.status_code == 200 and replay.json()["goal_id"] == gid
    assert (
        await h.client.post(
            "/api/v1/habits", headers=h.owner.headers, json={**body, "goal_id": gid}
        )
    ).status_code == 409
    linked_body = habit_payload(goal_id=gid)
    created = await h.client.post("/api/v1/habits", headers=h.owner.headers, json=linked_body)
    assert created.status_code == 201 and created.json()["goal_id"] == gid
    for method, path, payload in (
        ("POST", "/api/v1/habits", habit_payload(goal_id=gid)),
        ("PATCH", url, {"goal_id": gid}),
    ):
        responses = [
            await h.client.request(
                method,
                path,
                headers=h.owners[1].headers,
                json=payload if method == "POST" else {"goal_id": gid},
            )
        ]
        assert responses[0].status_code == 404
    archived = await h.client.delete(f"{PATH}/{gid}", headers=h.owner.headers)
    assert archived.status_code == 204 and not archived.content
    assert (await h.client.get(url, headers=h.owner.headers)).json()["goal_id"] is None
    assert (await h.client.patch(url, headers=h.owner.headers, json={"is_active": False})).json()[
        "goal_id"
    ] is None
    replay = await h.client.post("/api/v1/habits", headers=h.owner.headers, json=linked_body)
    assert replay.status_code == 200 and replay.json()["id"] == created.json()["id"]
    assert replay.json()["goal_id"] is None
    assert (
        await h.client.post(
            "/api/v1/habits", headers=h.owner.headers, json=habit_payload(goal_id=gid)
        )
    ).status_code == 409
    detached = await h.client.patch(url, headers=h.owner.headers, json={"goal_id": None})
    assert detached.status_code == 200 and detached.json()["goal_id"] is None
    assert (
        await h.client.patch(url, headers=h.owner.headers, json={"goal_id": gid})
    ).status_code == 409
    assert (
        await h.client.get(
            url + "/completions",
            headers=h.owner.headers,
            params={"from": "2020-01-01", "to": "2020-01-01"},
        )
    ).json() == [saved.json()]


async def test_database_cross_owner_checks_uniqueness_and_profile_cascade(h):
    goal = await create_goal(h)
    task = await create_task(h, goal)
    values = dict(
        profile_id=h.owner.profile_id,
        goal_id=UUID(goal["id"]),
        client_task_id=uuid4(),
        creation_fingerprint="0" * 64,
        label_kind="custom_local",
        position=0,
    )
    for changes in (
        {"profile_id": h.owners[1].profile_id},
        {"position": -1},
        {"client_task_id": UUID(task["client_task_id"])},
        {"label_kind": "preset"},
    ):
        h.store.add(GoalTask(**{**values, **changes}))
        with pytest.raises(IntegrityError):
            h.store.commit()
        h.store.rollback()
    body = habit_payload(goal_id=goal["id"])
    habit = (await h.client.post("/api/v1/habits", headers=h.owner.headers, json=body)).json()
    await h.client.post(
        "/api/v1/habits/" + habit["id"] + "/completions",
        headers=h.owner.headers,
        json={"client_completion_id": str(uuid4()), "completed_on": "2020-01-01"},
    )
    h.store.get(Habit, UUID(habit["id"])).profile_id = h.owners[1].profile_id
    with pytest.raises(IntegrityError):
        h.store.commit()
    h.store.rollback()
    assert (
        await h.client.delete("/api/v1/profiles/me", headers=h.owner.headers)
    ).status_code == 200
    for model in (Goal, GoalTask, Habit, HabitCompletion):
        assert h.store.scalar(select(func.count()).select_from(model)) == 0


async def test_foreign_and_missing_goal_links_have_same_404_and_never_mutate_habit(h):
    foreign = await h.client.post(PATH, headers=h.owners[1].headers, json=goal_payload())
    habit = (
        await h.client.post("/api/v1/habits", headers=h.owner.headers, json=habit_payload())
    ).json()
    url = "/api/v1/habits/" + habit["id"]
    for method, path in (("PATCH", url), ("POST", "/api/v1/habits")):
        responses = []
        for gid in (foreign.json()["id"], str(uuid4())):
            body = {"goal_id": gid} if method == "PATCH" else habit_payload(goal_id=gid)
            responses.append(
                await h.client.request(method, path, headers=h.owner.headers, json=body)
            )
        assert [r.status_code for r in responses] == [404, 404]
        assert responses[0].json() == responses[1].json()
    assert (await h.client.get(url, headers=h.owner.headers)).json() == habit


async def test_creation_uuid_scoped_to_owner_and_invalid_task_patch_is_atomic(h):
    body = goal_payload()
    goal = await create_goal(h, body)
    other = await h.client.post(PATH, headers=h.owners[1].headers, json=body)
    assert other.status_code == 201 and other.json()["id"] != goal["id"]
    t_body = task_payload()
    task = await create_task(h, goal, t_body)
    assert (
        await h.client.post(
            f"{PATH}/{other.json()['id']}/tasks", headers=h.owners[1].headers, json=t_body
        )
    ).status_code == 201
    url = f"{PATH}/{goal['id']}/tasks/{task['id']}"
    invalid = await h.client.patch(
        url,
        headers=h.owner.headers,
        json={"label_kind": "preset", "position": 3, "is_completed": True},
    )
    assert invalid.status_code == 422
    assert (await h.client.get(url, headers=h.owner.headers)).json() == task
    assert not h.store.dirty


def test_openapi_goals_tasks_habit_relation_and_private_contracts():
    schema = app.openapi()
    paths = {p: ops for p, ops in schema["paths"].items() if p.startswith(PATH)}
    assert sum(len(ops) for ops in paths.values()) == 10
    for ops in paths.values():
        for method, op in ops.items():
            assert op["security"] == [{"HTTPBearer": []}]
            assert {"401", "422"} <= op["responses"].keys()
            if method in {"post", "patch", "delete"}:
                assert {"404", "409", "429"} <= op["responses"].keys()
        if "post" in ops:
            assert {"200", "201"} <= ops["post"]["responses"].keys()
            assert "X-Total-Count" in ops["get"]["responses"]["200"]["headers"]
        if "delete" in ops:
            assert "content" not in ops["delete"]["responses"]["204"]
    components = schema["components"]["schemas"]
    for name in ("GoalCreate", "GoalPatch", "GoalRead", "TaskCreate", "TaskPatch", "TaskRead"):
        component = components[name]
        assert component["additionalProperties"] is False
        assert (
            not {"profile_id", "description", "personal_text", "creation_fingerprint"}
            & component["properties"].keys()
        )
        assert "title" in component["properties"]
        assert ("title_if_missing" in component["properties"]) == name.endswith("Patch")
        assert ("content_if_missing" in component["properties"]) == name.endswith("Patch")
    for name in ("GoalRead", "TaskRead"):
        for prop in ("id", "completed_at", "archived_at", "created_at", "updated_at"):
            assert components[name]["properties"][prop]["readOnly"]
    for name in ("GoalPatch", "TaskPatch"):
        for prop in ("label_kind", "is_completed"):
            assert "null" not in json.dumps(components[name]["properties"][prop])
    assert "null" not in json.dumps(components["TaskPatch"]["properties"]["position"])
    for name in ("HabitCreate", "HabitPatch", "HabitRead"):
        assert {"type": "null"} in components[name]["properties"]["goal_id"]["anyOf"]
        if name != "HabitRead":
            assert "goal_id" not in components[name].get("required", [])
