import asyncio
from datetime import UTC, datetime, timedelta
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import event, select

from app.models import (
    AgendaItem,
    FocusSession,
    Goal,
    GoalTask,
    GuidingIntention,
    Habit,
    HabitCompletion,
    MessageCreationReceipt,
    PersonalMessage,
    ProgressEvent,
)
from app.services import goals, habits, personal_messages
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_goals import PATH as GOALS
from tests.integration.test_goals import new_goal
from tests.test_agenda import agenda_payload, planning_payload
from tests.test_focus_contract import focus_payload
from tests.test_goals import goal_payload, task_payload
from tests.test_guiding_intentions import payload as intention_payload
from tests.test_habits import habit_payload

pytestmark = pytest.mark.integration
HABITS = "/api/v1/habits"
MESSAGES = "/api/v1/personal-messages"
AGENDA = "/api/v1/agenda/items"
DEPENDENTS = {"habit": (HABITS, Habit), "message": (MESSAGES, PersonalMessage)}


def dependent_payload(kind, goal_id, **changes):
    if kind == "habit":
        return habit_payload(goal_id=goal_id, **changes)
    return {
        "goal_id": goal_id,
        "client_message_id": str(uuid4()),
        "content": "Personal reminder\nSecond line",
        "triggers": ["start", "intervention"],
        **changes,
    }


async def create(client, headers, path, body):
    response = await client.post(path, headers=headers, json=body)
    assert response.status_code == 201, response.text
    return response.json()


@pytest.fixture
async def owner_goal(client):
    profile_id, token = await create_session(client)
    goal = await new_goal(client, token)
    return UUID(profile_id), authorization(token), goal


async def row_snapshot(db, model, *conditions):
    return {
        row["id"]: dict(row)
        for row in (await db.execute(select(model.__table__).where(*conditions))).mappings()
    }


@pytest.mark.parametrize("kind", [None, "habit", "message"])
async def test_archive_accepts_zero_or_one_dependency(client, owner_goal, kind):
    _, headers, goal = owner_goal
    if kind is not None:
        path, _ = DEPENDENTS[kind]
        resource = await create(client, headers, path, dependent_payload(kind, goal["id"]))
    url = f"{GOALS}/{goal['id']}"
    response = await client.delete(url, headers=headers)
    assert response.status_code == 204 and not response.content
    detail = await client.get(url, headers=headers)
    assert detail.status_code == 200 and detail.json()["archived_at"]
    if kind is not None:
        result = await client.get(f"{path}/{resource['id']}", headers=headers)
        assert result.status_code == 200 and result.json()["goal_id"] is None


async def test_archive_unlinks_all_states_preserving_history_and_creation_replays(
    client, session_factory, owner_goal
):
    profile_id, headers, goal = owner_goal
    goal_url = f"{GOALS}/{goal['id']}"
    old_goal_id = UUID(goal["id"])
    other_goal = await create(client, headers, GOALS, goal_payload())
    _, foreign_token = await create_session(client)
    foreign_headers = authorization(foreign_token)
    foreign_goal = await new_goal(client, foreign_token)
    intention = await create(client, headers, "/api/v1/guiding-intentions", intention_payload())
    task_body = task_payload(position=8)
    task = await create(client, headers, goal_url + "/tasks", task_body)
    archived_task = await create(client, headers, goal_url + "/tasks", task_payload(position=9))
    assert (
        await client.delete(f"{goal_url}/tasks/{archived_task['id']}", headers=headers)
    ).status_code == 204
    planned = await create(client, headers, AGENDA, planning_payload(task))
    personal = await create(client, headers, AGENDA, agenda_payload())
    focus = await create(
        client, headers, "/api/v1/focus-sessions", focus_payload(goal_task_id=task["id"])
    )
    finished = await client.patch(
        f"/api/v1/focus-sessions/{focus['id']}/finish",
        headers=headers,
        json={"outcome": "completed"},
    )
    assert finished.status_code == 200
    for url in (goal_url, f"{goal_url}/tasks/{task['id']}"):
        response = await client.patch(url, headers=headers, json={"is_completed": True})
        assert response.status_code == 200 and response.json()["completed_at"]
    assert {row["id"] for row in (await client.get(AGENDA, headers=headers)).json()} == {
        planned["id"],
        personal["id"],
    }

    habit_bodies = [
        habit_payload(
            goal_id=goal["id"],
            frequency_type="specific_days",
            days_of_week=[2, 4],
            scheduled_time="09:30:00",
            time_zone="America/Santiago",
        ),
        habit_payload(goal_id=goal["id"], is_active=False),
        habit_payload(goal_id=goal["id"]),
    ]
    linked_habits = [await create(client, headers, HABITS, body) for body in habit_bodies]
    active_habit_url = f"{HABITS}/{linked_habits[0]['id']}"
    completed = await create(
        client,
        headers,
        active_habit_url + "/completions",
        {"client_completion_id": str(uuid4()), "completed_on": "2020-01-01"},
    )
    assert (
        await client.delete(f"{HABITS}/{linked_habits[2]['id']}", headers=headers)
    ).status_code == 204
    message_bodies = [
        dependent_payload("message", goal["id"], intention_id=intention["id"]),
        dependent_payload("message", goal["id"], active=False),
    ]
    linked_messages = [await create(client, headers, MESSAGES, body) for body in message_bodies]
    for kind, (path, _) in DEPENDENTS.items():
        await create(client, headers, path, dependent_payload(kind, other_goal["id"]))
        await create(client, foreign_headers, path, dependent_payload(kind, foreign_goal["id"]))

    conditions = {
        Goal: (Goal.id.in_([old_goal_id, UUID(other_goal["id"]), UUID(foreign_goal["id"])]),),
        GoalTask: (GoalTask.goal_id == old_goal_id,),
        AgendaItem: (AgendaItem.id.in_([UUID(planned["id"]), UUID(personal["id"])]),),
        FocusSession: (FocusSession.id == UUID(focus["id"]),),
        ProgressEvent: (ProgressEvent.goal_id == old_goal_id,),
        HabitCompletion: (HabitCompletion.id == UUID(completed["id"]),),
        GuidingIntention: (GuidingIntention.id == UUID(intention["id"]),),
        Habit: (
            Habit.goal_id.in_([UUID(other_goal["id"]), UUID(foreign_goal["id"])])
            | (Habit.profile_id == profile_id),
        ),
        PersonalMessage: (
            PersonalMessage.goal_id.in_([UUID(other_goal["id"]), UUID(foreign_goal["id"])])
            | (PersonalMessage.profile_id == profile_id),
        ),
    }

    async def snapshot(db):
        rows = {model: await row_snapshot(db, model, *where) for model, where in conditions.items()}
        receipts = (
            await db.execute(
                select(MessageCreationReceipt.__table__)
                .where(MessageCreationReceipt.profile_id == profile_id)
                .order_by(MessageCreationReceipt.client_message_id)
            )
        ).all()
        return rows, receipts

    # Keep these mapped rows loaded to verify synchronize_session as well as persistence.
    async with session_factory() as db:
        loaded = [
            await db.get(Habit, UUID(linked_habits[0]["id"])),
            await db.get(PersonalMessage, UUID(linked_messages[0]["id"])),
        ]
        before, receipts_before = await snapshot(db)
        foreign = await client.delete(goal_url, headers=foreign_headers)
        missing = await client.delete(f"{GOALS}/{uuid4()}", headers=foreign_headers)
        assert foreign.status_code == missing.status_code == 404
        assert foreign.json() == missing.json()
        assert await snapshot(db) == (before, receipts_before)
        await goals.archive_goal(db, profile_id, old_goal_id)
        for current, model in zip(loaded, (Habit, PersonalMessage), strict=True):
            assert current.goal_id is None
            assert current.updated_at > before[model][current.id]["updated_at"]

    async with session_factory() as db:
        after, receipts_after = await snapshot(db)
    assert receipts_after == receipts_before and len(receipts_after) == 3
    assert len(after[ProgressEvent]) == 2
    assert after[Goal][old_goal_id]["archived_at"] is not None
    assert after[Goal][old_goal_id]["completed_at"] is not None
    for model, dependent_rows in [(Habit, linked_habits), (PersonalMessage, linked_messages)]:
        for resource in dependent_rows:
            key = UUID(resource["id"])
            assert after[model][key]["goal_id"] is None
            assert after[model][key]["updated_at"] > before[model][key]["updated_at"]
            before[model][key].update(goal_id=None, updated_at=after[model][key]["updated_at"])
    before[Goal][old_goal_id].update(
        archived_at=after[Goal][old_goal_id]["archived_at"],
        updated_at=after[Goal][old_goal_id]["updated_at"],
    )
    assert before == after

    repeat = await client.delete(goal_url, headers=headers)
    assert repeat.status_code == 204 and not repeat.content
    async with session_factory() as db:
        assert await snapshot(db) == (after, receipts_after)
    assert [row["id"] for row in (await client.get(GOALS, headers=headers)).json()] == [
        other_goal["id"],
    ]
    assert [row["id"] for row in (await client.get(AGENDA, headers=headers)).json()] == [
        personal["id"],
    ]
    historical = await client.get(f"{AGENDA}/{planned['id']}", headers=headers)
    assert historical.status_code == 200 and historical.json()["goal_task_id"] == task["id"]
    replay = await client.post(goal_url + "/tasks", headers=headers, json=task_body)
    assert replay.status_code == 200 and replay.json()["completed_at"]
    assert (
        await client.patch(f"{goal_url}/tasks/{task['id']}", headers=headers, json={"position": 1})
    ).status_code == 409

    for path, bodies, originals in (
        (HABITS, habit_bodies, linked_habits),
        (MESSAGES, message_bodies, linked_messages),
    ):
        for body, original in zip(bodies, originals, strict=True):
            replay = await client.post(path, headers=headers, json=body)
            assert replay.status_code == (200 if path == HABITS else 201)
            assert replay.json()["id"] == original["id"] and replay.json()["goal_id"] is None
        original = originals[0]
        stale = await client.patch(
            f"{path}/{original['id']}",
            headers={**headers, "If-Match": original["updated_at"]},
            json={},
        )
        assert stale.status_code == 409
    await create(
        client,
        headers,
        active_habit_url + "/completions",
        {"client_completion_id": str(uuid4()), "completed_on": "2020-01-02"},
    )
    deleted = await client.delete(f"{MESSAGES}/{linked_messages[0]['id']}", headers=headers)
    assert deleted.status_code == 204
    assert (await client.post(MESSAGES, headers=headers, json=message_bodies[0])).status_code == 409


async def test_repeat_archive_reconciles_legacy_links_without_rewriting_archive_time(
    client, session_factory, owner_goal
):
    _, headers, goal = owner_goal
    resources = {
        model: await create(client, headers, path, dependent_payload(kind, goal["id"]))
        for kind, (path, model) in DEPENDENTS.items()
    }
    old_archive = datetime(2026, 1, 1, tzinfo=UTC)
    async with session_factory() as db:
        stored = await db.get(Goal, UUID(goal["id"]))
        stored.archived_at = old_archive
        await db.commit()
        original_update = stored.updated_at
    assert (await client.delete(f"{GOALS}/{goal['id']}", headers=headers)).status_code == 204
    async with session_factory() as db:
        stored = await db.get(Goal, UUID(goal["id"]))
        assert stored.archived_at == old_archive and stored.updated_at == original_update
        for model, resource in resources.items():
            assert (await db.get(model, UUID(resource["id"]))).goal_id is None


async def test_message_update_failure_rolls_back_goal_and_habit(
    client, session_factory, integration_engine, owner_goal
):
    profile_id, headers, goal = owner_goal
    resources = {
        model: await create(client, headers, path, dependent_payload(kind, goal["id"]))
        for kind, (path, model) in DEPENDENTS.items()
    }

    async def snapshot():
        async with session_factory() as db:
            return {
                model: await row_snapshot(db, model, model.profile_id == profile_id)
                for model in (Goal, Habit, PersonalMessage)
            }

    before = await snapshot()
    completed = []

    def observe(_conn, _cursor, sql, _params, _context, _many):
        if sql.startswith(("UPDATE goals ", "UPDATE habits ")):
            completed.append(sql.split()[1])

    def fail_message_update(_conn, _cursor, sql, _params, _context, _many):
        if sql.startswith("UPDATE personal_messages "):
            assert completed == ["goals", "habits"]
            raise RuntimeError("injected unlink failure after goal and habit updates")

    engine = integration_engine.sync_engine
    event.listen(engine, "after_cursor_execute", observe)
    event.listen(engine, "before_cursor_execute", fail_message_update)
    url = f"{GOALS}/{goal['id']}"
    try:
        with pytest.raises(RuntimeError, match="injected unlink failure"):
            await client.delete(url, headers=headers)
    finally:
        event.remove(engine, "before_cursor_execute", fail_message_update)
        event.remove(engine, "after_cursor_execute", observe)

    assert await snapshot() == before
    assert (await client.delete(url, headers=headers)).status_code == 204
    async with session_factory() as db:
        for model, resource in resources.items():
            assert (await db.get(model, UUID(resource["id"]))).goal_id is None


async def ordered_requests(client, headers, engine, monkeypatch, first, second):
    acquired, contender, release = asyncio.Event(), asyncio.Event(), asyncio.Event()
    lock_owner = goals.lock_owner

    async def hold_first(db, profile_id):
        await lock_owner(db, profile_id)
        if not acquired.is_set():
            acquired.set()
            await asyncio.wait_for(release.wait(), timeout=10)

    def observe_lock(_conn, _cursor, sql, _params, _context, _many):
        if acquired.is_set() and "anonymous_profiles.id" in sql and "FOR UPDATE" in sql:
            contender.set()

    for service in (goals, habits, personal_messages):
        monkeypatch.setattr(service, "lock_owner", hold_first)
    event.listen(engine.sync_engine, "before_cursor_execute", observe_lock)

    async def request(spec):
        method, path, body = spec
        return await client.request(method, path, headers=headers, json=body)

    tasks = []
    try:
        tasks.append(asyncio.create_task(request(first)))
        await asyncio.wait_for(acquired.wait(), timeout=10)
        tasks.append(asyncio.create_task(request(second)))
        await asyncio.wait_for(contender.wait(), timeout=10)
        assert all(not task.done() for task in tasks)
        release.set()
        return await asyncio.wait_for(asyncio.gather(*tasks), timeout=10)
    finally:
        event.remove(engine.sync_engine, "before_cursor_execute", observe_lock)
        for task in tasks:
            if not task.done():
                task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


@pytest.mark.parametrize("kind", ["habit", "message"])
@pytest.mark.parametrize("operation", ["create", "attach", "move"])
@pytest.mark.parametrize("archive_first", [False, True])
async def test_archive_serializes_relationship_writes_in_both_orders(
    client,
    session_factory,
    integration_engine,
    owner_goal,
    monkeypatch,
    kind,
    operation,
    archive_first,
):
    profile_id, headers, goal = owner_goal
    path, model = DEPENDENTS[kind]
    goal_url = f"{GOALS}/{goal['id']}"
    goal_id = UUID(goal["id"])
    other_id = None
    if operation == "create":
        write = ("POST", path, dependent_payload(kind, goal["id"]))
    elif operation == "attach":
        resource = await create(client, headers, path, dependent_payload(kind, None))
        write = ("PATCH", f"{path}/{resource['id']}", {"goal_id": goal["id"]})
    else:
        other = await create(client, headers, GOALS, goal_payload())
        other_id = UUID(other["id"])
        resource = await create(client, headers, path, dependent_payload(kind, goal["id"]))
        write = ("PATCH", f"{path}/{resource['id']}", {"goal_id": other["id"]})
    archive = ("DELETE", goal_url, None)
    requests = (archive, write) if archive_first else (write, archive)
    responses = await ordered_requests(client, headers, integration_engine, monkeypatch, *requests)
    archive_result, write_result = responses if archive_first else responses[::-1]
    assert archive_result.status_code == 204 and not archive_result.content
    if archive_first and operation != "move":
        assert write_result.status_code == 409
    else:
        assert write_result.status_code == (201 if operation == "create" else 200)
    async with session_factory() as db:
        assert (await db.get(Goal, goal_id)).archived_at is not None
        links = list(await db.scalars(select(model.goal_id).where(model.profile_id == profile_id)))
        assert links == ([] if archive_first and operation == "create" else [other_id])


async def test_concurrent_archives_preserve_first_timestamp(
    client, session_factory, integration_engine, owner_goal, monkeypatch
):
    _, headers, goal = owner_goal
    for kind, (path, _) in DEPENDENTS.items():
        await create(client, headers, path, dependent_payload(kind, goal["id"]))
    first_time = datetime.now(UTC)
    monkeypatch.setattr(
        goals,
        "datetime",
        Mock(now=Mock(side_effect=[first_time, first_time + timedelta(seconds=1)])),
    )
    request = ("DELETE", f"{GOALS}/{goal['id']}", None)
    responses = await ordered_requests(
        client, headers, integration_engine, monkeypatch, request, request
    )
    assert [(r.status_code, r.content) for r in responses] == [(204, b""), (204, b"")]
    async with session_factory() as db:
        goal_id = UUID(goal["id"])
        assert (await db.get(Goal, goal_id)).archived_at == first_time
        for _, model in DEPENDENTS.values():
            assert not list(await db.scalars(select(model.id).where(model.goal_id == goal_id)))
