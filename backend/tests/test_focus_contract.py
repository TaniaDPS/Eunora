from datetime import UTC, datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import func, select

from app.api.routes import focus as routes
from app.domain.enums import FocusOutcome
from app.models import FocusEvent, FocusSession, GoalTask, Intention, InterventionPreference
from app.services import focus, metrics
from tests.test_agenda import planning_payload
from tests.test_goals import create_goal, create_task
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/focus-sessions"
BASE = datetime.now(UTC) - timedelta(hours=3)
VERSION = "categories-provisional-v1"


def focus_payload(**changes):
    return {
        "client_focus_id": str(uuid4()),
        "category": "study",
        "category_taxonomy_version": VERSION,
        "planned_duration_seconds": 1800,
        **changes,
    }


@pytest.fixture
def h(owners_client, monkeypatch):
    clock = Mock()
    clock.now.return_value = BASE
    for module in (focus, routes, metrics):
        monkeypatch.setattr(module, "datetime", clock)
    return SimpleNamespace(**vars(owners_client), owner=owners_client.owners[0], clock=clock)


async def start(h, body=None):
    response = await h.client.post(PATH, headers=h.owner.headers, json=body or focus_payload())
    assert response.status_code == 201, response.text
    return response.json()


async def send_event(h, session, action, minute, key=None, **changes):
    h.clock.now.return_value = max(h.clock.now.return_value, BASE + timedelta(minutes=minute))
    body = {
        "client_event_id": key or str(uuid4()),
        "action": action,
        "occurred_at": (BASE + timedelta(minutes=minute)).isoformat(),
        **changes,
    }
    return await h.client.post(f"{PATH}/{session['id']}/events", headers=h.owner.headers, json=body)


async def finish(h, session, minute, **changes):
    h.clock.now.return_value = BASE + timedelta(minutes=minute)
    body = {
        "client_finish_id": str(uuid4()),
        "outcome": "completed",
        "ended_at": h.clock.now.return_value.isoformat(),
        **changes,
    }
    response = await h.client.patch(
        f"{PATH}/{session['id']}/finish", headers=h.owner.headers, json=body
    )
    return response, body


async def test_ten_work_five_pause_ten_work_is_twenty_effective_and_finish_replays(h):
    session = await start(h)
    assert session["timing_version"] == "focus-v1"
    assert session["phase"] == "work" and session["effective_duration_seconds"] == 0
    key = str(uuid4())
    paused = await send_event(h, session, "pause", 10, key)
    assert paused.status_code == 201
    assert paused.json()["phase_after"] == "paused_work"
    assert (await send_event(h, session, "resume", 15)).status_code == 201
    response, body = await finish(h, session, 25)
    assert response.status_code == 200, response.text
    assert response.json()["effective_duration_seconds"] == 1200
    assert response.json()["phase"] == "ended"
    url = f"{PATH}/{session['id']}"
    assert (await h.client.get(url, headers=h.owner.headers)).json() == response.json()
    assert (await h.client.get(PATH + "/active", headers=h.owner.headers)).status_code == 404
    h.clock.now.return_value += timedelta(minutes=10)
    retry = await h.client.patch(url + "/finish", headers=h.owner.headers, json=body)
    assert retry.json() == response.json()
    assert retry.status_code == 200
    changed = await h.client.patch(
        url + "/finish", headers=h.owner.headers, json={**body, "outcome": "abandoned"}
    )
    assert changed.status_code == 409
    replay = await send_event(h, session, "pause", 10, key)
    assert replay.status_code == 200 and replay.json() == paused.json()
    changed = await send_event(h, session, "resume", 10, key)
    assert changed.status_code == 409
    events = await h.client.get(url + "/events?limit=2&offset=2", headers=h.owner.headers)
    assert events.status_code == 200 and events.headers["X-Total-Count"] == "4"
    assert [e["action"] for e in events.json()] == ["resume", "completed"]
    page = await h.client.get(
        PATH,
        headers=h.owner.headers,
        params={"client_focus_id": session["client_focus_id"], "outcome": "completed"},
    )
    assert page.headers["X-Total-Count"] == "1"
    assert page.json() == [response.json()]


async def test_rest_pause_and_resume_never_count_as_work(h):
    session = await start(h)
    for action, minute, phase in [
        ("start_rest", 10, "rest"),
        ("pause", 11, "paused_rest"),
        ("resume", 14, "rest"),
        ("end_rest", 15, "work"),
    ]:
        response = await send_event(h, session, action, minute)
        assert response.status_code == 201, response.text
        assert response.json()["phase_after"] == phase
        if phase != "work":
            active = await h.client.get(PATH + "/active", headers=h.owner.headers)
            assert active.json()["phase"] == phase
            assert active.json()["effective_duration_seconds"] == 600
            assert (
                await h.client.post(PATH, headers=h.owner.headers, json=focus_payload())
            ).status_code == 409
    done, _ = await finish(h, session, 25, outcome="abandoned")
    assert done.status_code == 200
    assert done.json()["effective_duration_seconds"] == 1200
    history = await h.client.get(f"{PATH}/{session['id']}/events", headers=h.owner.headers)
    assert history.json()[-1]["action"] == "abandoned"


@pytest.mark.parametrize(
    "body,status",
    [
        ({"action": "resume"}, 409),
        ({"action": "end_rest"}, 409),
        ({"action": "start"}, 422),
        ({"action": "completed"}, 422),
        ({"occurred_at": (BASE - timedelta(seconds=1)).isoformat()}, 422),
        ({"occurred_at": (BASE + timedelta(seconds=3)).isoformat()}, 422),
        ({"occurred_at": "2026-01-01T10:00:00"}, 422),
        ({"note": "private text"}, 422),
    ],
)
async def test_invalid_events_do_not_change_timing(h, body, status):
    session = await start(h)
    url = f"{PATH}/{session['id']}"
    event = {"client_event_id": str(uuid4()), "action": "pause", **body}
    before = list(h.store.scalars(select(FocusEvent)))
    response = await h.client.post(url + "/events", headers=h.owner.headers, json=event)
    assert response.status_code == status, response.text
    assert list(h.store.scalars(select(FocusEvent))) == before
    assert (await h.client.get(url, headers=h.owner.headers)).json()["phase"] == "work"


async def test_reordered_events_and_cross_session_keys_are_rejected(h):
    session = await start(h)
    key = str(uuid4())
    assert (await send_event(h, session, "pause", 10, key)).status_code == 201
    assert (await send_event(h, session, "resume", 9)).status_code == 409
    assert (await send_event(h, session, "pause", 10)).status_code == 409
    response, _ = await finish(h, session, 10)
    assert response.status_code == 200
    second = await start(h)
    assert (await send_event(h, second, "pause", 10, key)).status_code == 409
    assert h.store.scalar(select(func.count()).select_from(FocusEvent)) == 4


async def test_equal_times_replay_with_equivalent_offset(h):
    session = await start(h)
    key = str(uuid4())
    first = await send_event(h, session, "pause", 10, key)
    changed_offset = (BASE + timedelta(minutes=10)).astimezone(timezone(timedelta(hours=-3)))
    replay = await send_event(h, session, "pause", 10, key, occurred_at=changed_offset.isoformat())
    assert replay.status_code == 200 and replay.json() == first.json()
    # A resume at the same instant is a zero-duration pause, not a duplicate interval.
    assert (await send_event(h, session, "resume", 10)).status_code == 201
    done, _ = await finish(h, session, 20)
    assert done.json()["effective_duration_seconds"] == 1200


async def test_detail_events_and_finish_have_identical_foreign_and_missing_responses(h):
    session = await start(h)
    other = h.owners[1].headers
    for method, suffix, body in [
        ("GET", "", None),
        ("GET", "/events", None),
        ("POST", "/events", {"client_event_id": str(uuid4()), "action": "pause"}),
        ("PATCH", "/finish", {"client_finish_id": str(uuid4()), "outcome": "completed"}),
    ]:
        foreign = await h.client.request(
            method, PATH + "/" + session["id"] + suffix, headers=other, json=body
        )
        missing = await h.client.request(
            method, PATH + "/" + str(uuid4()) + suffix, headers=other, json=body
        )
        assert foreign.status_code == missing.status_code == 404
        assert foreign.json() == missing.json()
    assert (
        await h.client.get(
            PATH, headers=other, params={"client_focus_id": session["client_focus_id"]}
        )
    ).json() == []


async def test_legacy_timing_stays_unknown_without_synthetic_backfill(h):
    legacy = FocusSession(
        profile_id=h.owner.profile_id,
        client_focus_id=uuid4(),
        category="study",
        category_taxonomy_version=VERSION,
        planned_duration_seconds=1800,
        started_at=BASE,
        outcome=FocusOutcome.ACTIVE,
    )
    h.store.add(legacy)
    h.store.commit()
    session = {"id": str(legacy.id)}
    url = f"{PATH}/{legacy.id}"
    assert (await h.client.get(url, headers=h.owner.headers)).json()[
        "effective_duration_seconds"
    ] is None
    assert (await send_event(h, session, "pause", 10)).status_code == 201
    assert (await send_event(h, session, "resume", 15)).status_code == 201
    done, _ = await finish(h, session, 25)
    assert done.json()["timing_version"] == "legacy-partial"
    assert done.json()["effective_duration_seconds"] is None
    assert h.store.scalar(select(func.count()).select_from(FocusEvent)) == 3


async def test_sources_are_owned_available_and_replay_does_not_revalidate_them(h):
    goal = await create_goal(h)
    task = await create_task(h, goal)
    agenda = await h.client.post(
        "/api/v1/agenda/items", headers=h.owner.headers, json=planning_payload(task)
    )
    assert agenda.status_code == 201
    body = focus_payload(agenda_item_id=agenda.json()["id"])
    session = await start(h, body)
    assert session["agenda_item_id"] == agenda.json()["id"]
    await h.client.delete("/api/v1/agenda/items/" + agenda.json()["id"], headers=h.owner.headers)
    replay = await h.client.post(PATH, headers=h.owner.headers, json=body)
    assert replay.status_code == 200 and replay.json()["id"] == session["id"]
    await finish(h, session, 1)
    assert h.store.get(GoalTask, UUID(task["id"])).completed_at is None
    archived = await h.client.post(
        PATH, headers=h.owner.headers, json=focus_payload(agenda_item_id=agenda.json()["id"])
    )
    assert archived.status_code == 409
    foreign = await h.client.post(
        PATH, headers=h.owners[1].headers, json=focus_payload(goal_task_id=task["id"])
    )
    assert foreign.status_code == 404
    assert (
        await h.client.post(
            PATH,
            headers=h.owner.headers,
            json=focus_payload(goal_task_id=task["id"], agenda_item_id=agenda.json()["id"]),
        )
    ).status_code == 422


async def test_paused_rest_and_boundary_metrics_abstain_and_delayed_pause_cannot_rewrite_metric(h):
    session = await start(h)
    preference = h.store.get(InterventionPreference, h.owner.profile_id)
    preference.max_per_24_hours = 20
    h.store.commit()
    assert (await send_event(h, session, "pause", 10)).status_code == 201
    assert (await send_event(h, session, "resume", 15)).status_code == 201
    assert (await send_event(h, session, "start_rest", 21)).status_code == 201
    assert (await send_event(h, session, "end_rest", 26)).status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=31)
    for begin, end, category, valid in [
        (9, 11, "entertainment", False),
        (11, 14, "social", False),
        (14, 16, "communication", False),
        (16, 21, "social", True),
        (21, 26, "video", False),
        (26, 31, "video", True),
    ]:
        metric = {
            "client_metric_id": str(uuid4()),
            "focus_session_id": session["id"],
            "observed_category": category,
            "category_taxonomy_version": VERSION,
            "window_start": (BASE + timedelta(minutes=begin)).isoformat(),
            "window_end": (BASE + timedelta(minutes=end)).isoformat(),
            "observed_duration_seconds": 60 * (end - begin),
            "opening_count": 4,
            "coverage_complete": True,
        }
        response = await h.client.post(
            "/api/v1/usage-metrics", headers=h.owner.headers, json=metric
        )
        assert response.status_code == 201, response.text
        data = response.json()
        assert data["metric"]["divergence_detected"] is valid
        if not valid:
            assert data["metric"]["detection_reason"] == "insufficient_context"
            assert data["intervention"] is None
    late = await send_event(
        h, session, "pause", 31, occurred_at=(BASE + timedelta(minutes=30)).isoformat()
    )
    assert late.status_code == 409
    assert "metric window" in late.text


@pytest.mark.parametrize("ends_after_minutes,valid", [(None, True), (8, False), (12, True)])
async def test_focus_metric_respects_optional_intention_end(h, ends_after_minutes, valid):
    preference = h.store.get(InterventionPreference, h.owner.profile_id)
    preference.max_per_24_hours = 20
    intention = Intention(
        profile_id=h.owner.profile_id,
        category="study",
        category_taxonomy_version=VERSION,
        starts_at=BASE - timedelta(minutes=1),
        ends_at=(
            BASE + timedelta(minutes=ends_after_minutes) if ends_after_minutes is not None else None
        ),
    )
    h.store.add(intention)
    h.store.commit()
    session = await start(
        h, focus_payload(intention_id=str(intention.id), planned_duration_seconds=420)
    )
    assert (await send_event(h, session, "pause", 2)).status_code == 201
    assert (await send_event(h, session, "resume", 7)).status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=12)
    response = await h.client.post(
        "/api/v1/usage-metrics",
        headers=h.owner.headers,
        json={
            "client_metric_id": str(uuid4()),
            "focus_session_id": session["id"],
            "observed_category": "social",
            "category_taxonomy_version": VERSION,
            "window_start": (BASE + timedelta(minutes=7)).isoformat(),
            "window_end": (BASE + timedelta(minutes=12)).isoformat(),
            "observed_duration_seconds": 300,
            "opening_count": 4,
            "coverage_complete": True,
        },
    )
    assert response.status_code == 201, response.text
    data = response.json()
    assert data["metric"]["divergence_detected"] is valid
    if valid:
        assert data["metric"]["detection_reason"] != "insufficient_context"
        assert data["intervention"] is not None
    else:
        assert data["metric"]["detection_reason"] == "insufficient_context"
        assert data["intervention"] is None


async def test_pauses_do_not_extend_the_associated_intention(h):
    intention = Intention(
        profile_id=h.owner.profile_id,
        category="study",
        category_taxonomy_version=VERSION,
        starts_at=BASE - timedelta(minutes=1),
        ends_at=BASE + timedelta(minutes=20),
    )
    h.store.add(intention)
    h.store.commit()
    session = await start(
        h, focus_payload(intention_id=str(intention.id), planned_duration_seconds=600)
    )
    assert (await send_event(h, session, "pause", 5)).status_code == 201
    assert (await send_event(h, session, "resume", 25)).status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=30)
    response = await h.client.post(
        "/api/v1/usage-metrics",
        headers=h.owner.headers,
        json={
            "client_metric_id": str(uuid4()),
            "focus_session_id": session["id"],
            "observed_category": "social",
            "category_taxonomy_version": VERSION,
            "window_start": (BASE + timedelta(minutes=25)).isoformat(),
            "window_end": (BASE + timedelta(minutes=30)).isoformat(),
            "observed_duration_seconds": 300,
            "opening_count": 4,
        },
    )
    assert response.status_code == 201, response.text
    assert response.json()["metric"]["detection_reason"] == "insufficient_context"
    assert response.json()["intervention"] is None


@pytest.mark.parametrize("action", ["pause", "finish"])
@pytest.mark.parametrize("ahead", [timedelta(milliseconds=600), timedelta(seconds=2)])
async def test_small_future_clock_skew_is_clamped_and_replay_stays_stable(h, action, ahead):
    session = await start(h)
    server_time = BASE + timedelta(minutes=10)
    h.clock.now.return_value = server_time
    key = str(uuid4())
    requested = (server_time + ahead).isoformat()
    if action == "finish":
        method = h.client.patch
        path = f"{PATH}/{session['id']}/finish"
        body = {"client_finish_id": key, "outcome": "completed", "ended_at": requested}
    else:
        method = h.client.post
        path = f"{PATH}/{session['id']}/events"
        body = {"client_event_id": key, "action": "pause", "occurred_at": requested}
    accepted = await method(path, headers=h.owner.headers, json=body)
    assert accepted.status_code == (200 if action == "finish" else 201), accepted.text
    events = (await h.client.get(f"{PATH}/{session['id']}/events", headers=h.owner.headers)).json()
    assert focus.utc(datetime.fromisoformat(events[-1]["occurred_at"])) == server_time
    assert focus.utc(datetime.fromisoformat(events[-1]["received_at"])) == server_time
    if action == "finish":
        assert focus.utc(datetime.fromisoformat(accepted.json()["ended_at"])) == server_time
        assert accepted.json()["effective_duration_seconds"] == 600
    h.clock.now.return_value += timedelta(seconds=5)
    replay = await method(path, headers=h.owner.headers, json=body)
    assert replay.status_code == 200 and replay.json() == accepted.json()
    events = (await h.client.get(f"{PATH}/{session['id']}/events", headers=h.owner.headers)).json()
    assert len(events) == 2
    field = "ended_at" if action == "finish" else "occurred_at"
    changed = await method(
        path, headers=h.owner.headers, json={**body, field: server_time.isoformat()}
    )
    assert changed.status_code == 409


@pytest.mark.parametrize("action", ["pause", "finish"])
async def test_future_clock_skew_over_two_seconds_is_still_rejected(h, action):
    session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=10)
    requested = (h.clock.now.return_value + timedelta(seconds=2, microseconds=1)).isoformat()
    key = str(uuid4())
    if action == "finish":
        response = await h.client.patch(
            f"{PATH}/{session['id']}/finish",
            headers=h.owner.headers,
            json={"client_finish_id": key, "outcome": "completed", "ended_at": requested},
        )
    else:
        response = await h.client.post(
            f"{PATH}/{session['id']}/events",
            headers=h.owner.headers,
            json={"client_event_id": key, "action": "pause", "occurred_at": requested},
        )
    assert response.status_code == 422
    events = (await h.client.get(f"{PATH}/{session['id']}/events", headers=h.owner.headers)).json()
    assert len(events) == 1


async def test_finish_without_key_remains_compatible_and_future_or_reordered_end_is_rejected(h):
    session = await start(h)
    assert (await send_event(h, session, "pause", 10)).status_code == 201
    rejected, _ = await finish(h, session, 15, ended_at=(BASE + timedelta(minutes=9)).isoformat())
    assert rejected.status_code == 409
    rejected, _ = await finish(h, session, 15, ended_at=(BASE + timedelta(minutes=16)).isoformat())
    assert rejected.status_code == 422
    url = f"{PATH}/{session['id']}/finish"
    rejected = await h.client.patch(
        url,
        headers=h.owner.headers,
        json={
            "outcome": "completed",
            "ended_at": (BASE + timedelta(minutes=15)).isoformat(),
        },
    )
    assert rejected.status_code == 422
    done = await h.client.patch(url, headers=h.owner.headers, json={"outcome": "completed"})
    assert done.status_code == 200
    assert done.json()["effective_duration_seconds"] == 600
    assert (
        await h.client.patch(url, headers=h.owner.headers, json={"outcome": "completed"})
    ).status_code == 409


async def test_lost_creation_and_server_timed_finish_are_recoverable(h):
    body = focus_payload()
    session = await start(h, body)
    h.clock.now.return_value = BASE + timedelta(minutes=20)
    found = await h.client.get(
        PATH, headers=h.owner.headers, params={"client_focus_id": body["client_focus_id"]}
    )
    assert [row["id"] for row in found.json()] == [session["id"]]
    assert (await h.client.post(PATH, headers=h.owner.headers, json=body)).status_code == 200
    finish_body = {"client_finish_id": str(uuid4()), "outcome": "completed"}
    url = f"{PATH}/{session['id']}/finish"
    committed = await h.client.patch(url, headers=h.owner.headers, json=finish_body)
    h.clock.now.return_value += timedelta(hours=1)
    replay = await h.client.patch(url, headers=h.owner.headers, json=finish_body)
    assert replay.status_code == 200 and replay.json() == committed.json()
    filtered = await h.client.get(
        PATH,
        headers=h.owner.headers,
        params={
            "started_from": BASE.isoformat(),
            "started_until": (BASE + timedelta(seconds=1)).isoformat(),
        },
    )
    assert filtered.headers["X-Total-Count"] == "1"
    assert filtered.json()[0]["id"] == session["id"]


@pytest.mark.parametrize(
    "params",
    [
        {"started_from": "2026-01-01T00:00:00"},
        {"outcome": "paused"},
        {"limit": 101},
        {"started_from": "2026-02-01T00:00:00Z", "started_until": "2026-01-01T00:00:00Z"},
    ],
)
async def test_history_filters_validate_before_query(h, params):
    response = await h.client.get(PATH, headers=h.owner.headers, params=params)
    assert response.status_code == 422
