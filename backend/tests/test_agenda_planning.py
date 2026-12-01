import copy
from datetime import UTC, datetime, time, timedelta
from unittest.mock import AsyncMock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import func, select

from app.core.errors import AppError
from app.domain.agenda_planning import (
    Interval,
    conflicts,
    first_fit,
    local_time,
    overlaps,
    recommend,
    ticks,
)
from app.main import app
from app.models import AgendaReplanApplication
from app.services import agenda_planning as planning
from tests.test_agenda import agenda_payload, create, planning_payload
from tests.test_goals import create_goal, create_task
from tests.test_goals import h as h
from tests.test_habits import habit_payload
from tests.test_owner_isolation import owners_client as owners_client
from tests.test_owner_isolation import snapshot

PATH = "/api/v1/agenda"
DAY = "2030-01-02"
NOW = datetime(2030, 1, 1, 8, tzinfo=UTC)


@pytest.fixture(autouse=True)
def planning_clock(monkeypatch):
    monkeypatch.setattr(planning, "utc_now", lambda: NOW)


def block(start, end, item_id=None, kind="agenda_item"):
    return Interval(kind, item_id or uuid4(), start, end)


@pytest.mark.parametrize(
    "a,b,expected",
    [
        ((9, 11), (11, 13), False),
        ((9, 11), (8, 9), False),
        ((9, 11), (10, 12), True),
        ((9, 11), (9, 11), True),
        ((9, 13), (10, 11), True),
    ],
)
def test_half_open_overlap_boundaries(a, b, expected):
    assert overlaps(block(*a), block(*b)) is expected


@pytest.mark.parametrize(
    "start,end,duration,occupied,expected",
    [
        (8, 18, 2, [], 8),
        (9, 18, 2, [(9, 11)], 11),
        (9, 13, 2, [(9, 11)], 11),
        (9, 12, 2, [(9, 11)], None),
        (9, 18, 2, [(9, 11), (10, 12), (12, 13)], 13),
        (9, 18, 2, [(6, 8), (11, 12)], 9),
    ],
)
def test_first_fit_preserves_duration_and_respects_endpoints(
    start, end, duration, occupied, expected
):
    assert first_fit(start, end, duration, [block(*b) for b in occupied]) == expected


def test_alternatives_deterministic_order_precision_and_no_new_overlaps():
    first, second = UUID(int=1), UUID(int=2)
    movable = [block(540, 660, second), block(540, 600, first)]
    fixed = [block(540, 660)]
    plans = recommend(movable, fixed, 480, 1080, 0, {}, 15, 3)
    assert plans == recommend(
        list(reversed(movable)), list(reversed(fixed)), 480, 1080, 0, {}, 15, 3
    )
    assert len(plans) == 3
    assert plans[0][0].id == first and plans[0][0].start == 660
    assert [p[0].start for p in plans] == [660, 675, 690]
    for plan in plans:
        assert not conflicts([*fixed, *plan])
        assert [p.end - p.start for p in plan] == [60, 120]
    value = time(9, 1, 2, 123456)
    assert local_time(ticks(value)) == value


def test_explicit_alternative_and_full_window_have_clear_outcomes():
    item = block(9, 11)
    assert recommend([item], [block(9, 11)], 8, 18, 0, {item.id: 14}, 1, 3)[0][0].start == 14
    assert recommend([item], [block(9, 11)], 8, 18, 0, {item.id: 10}, 1, 3) == []
    assert recommend([item], [block(8, 18)], 8, 18, 0, {}, 1, 3) == []


def request_for(items, **changes):
    return {
        "date": DAY,
        "time_zone": "UTC",
        "movable_item_ids": [i["id"] for i in items],
        "window_start": "08:00:00",
        "window_end": "18:00:00",
        **changes,
    }


async def scenario(h):
    meeting = await create(
        h,
        agenda_payload(
            scheduled_date=DAY, time_zone="UTC", start_time="09:00:00", end_time="11:00:00"
        ),
    )
    project = await create(
        h,
        agenda_payload(
            scheduled_date=DAY, time_zone="UTC", start_time="09:00:00", end_time="11:00:00"
        ),
    )
    return meeting, project


async def preview(h, request):
    response = await h.client.post(
        PATH + "/replanning/preview", headers=h.owner.headers, json=request
    )
    assert response.status_code == 200, response.text
    return response.json()


async def apply(h, proposal, client_id=None, headers=None):
    return await h.client.post(
        PATH + "/replanning/apply",
        headers=headers or h.owner.headers,
        json={"client_application_id": client_id or str(uuid4()), "proposal": proposal},
    )


async def test_acceptance_preview_has_no_writes_apply_exact_and_replay_never_reverts(h):
    meeting, project = await scenario(h)
    before = snapshot(h.store)
    h.db.add.reset_mock()
    h.db.commit.reset_mock()
    result = await preview(h, request_for([project]))
    assert result["status"] == "ready" and len(result["conflicts"]) == 1
    assert snapshot(h.store) == before and not h.store.dirty
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()
    proposal = result["proposals"][0]
    assert [(m["start_time"], m["end_time"]) for m in proposal["moves"]] == [
        ("11:00:00", "13:00:00")
    ]
    client_id = str(uuid4())
    applied = await apply(h, proposal, client_id)
    assert applied.status_code == 201, applied.text
    assert applied.json()["changes"] == proposal["moves"]
    assert (
        await h.client.get(PATH + "/items/" + meeting["id"], headers=h.owner.headers)
    ).json() == meeting
    current = (await h.client.get(PATH + "/items/" + project["id"], headers=h.owner.headers)).json()
    assert (current["start_time"], current["end_time"]) == ("11:00:00", "13:00:00")
    await h.client.patch(
        PATH + "/items/" + project["id"],
        headers=h.owner.headers,
        json={"start_time": "14:00:00", "end_time": "16:00:00"},
    )
    replay = await apply(h, proposal, client_id)
    assert replay.status_code == 200 and replay.json() == applied.json()
    current = (await h.client.get(PATH + "/items/" + project["id"], headers=h.owner.headers)).json()
    assert current["start_time"] == "14:00:00"
    assert h.store.scalar(select(func.count()).select_from(AgendaReplanApplication)) == 1
    changed = copy.deepcopy(proposal)
    changed["moves"][0]["start_time"] = "12:00:00"
    assert (await apply(h, changed, client_id)).status_code == 409


async def test_choose_returned_alternative_and_explicit_time(h):
    _, project = await scenario(h)
    result = await preview(h, request_for([project]))
    alternative = result["proposals"][1]
    assert alternative["moves"][0]["start_time"] == "11:15:00"
    assert (await apply(h, alternative)).status_code == 201
    chosen = await preview(
        h,
        request_for(
            [project],
            preferred_starts=[{"agenda_item_id": project["id"], "start_time": "15:00:00"}],
        ),
    )
    assert len(chosen["proposals"]) == 1
    assert chosen["proposals"][0]["moves"][0]["start_time"] == "15:00:00"
    assert (await apply(h, chosen["proposals"][0])).status_code == 201


async def test_multiple_moves_preserve_duration_and_manual_choice_can_be_earlier(h):
    _, first = await scenario(h)
    second = await create(
        h,
        agenda_payload(
            scheduled_date=DAY, time_zone="UTC", start_time="12:00:00", end_time="13:00:00"
        ),
    )
    proposal = (await preview(h, request_for([second, first])))["proposals"][0]
    assert [(m["start_time"], m["end_time"]) for m in proposal["moves"]] == [
        ("11:00:00", "13:00:00"),
        ("13:00:00", "14:00:00"),
    ]
    assert (await apply(h, proposal)).status_code == 201
    later = await preview(
        h,
        request_for(
            [first], preferred_starts=[{"agenda_item_id": first["id"], "start_time": "15:00:00"}]
        ),
    )
    assert (await apply(h, later["proposals"][0])).status_code == 201
    earlier = await preview(
        h,
        request_for(
            [first], preferred_starts=[{"agenda_item_id": first["id"], "start_time": "11:00:00"}]
        ),
    )
    assert earlier["proposals"][0]["moves"][0]["start_time"] == "11:00:00"
    assert (await apply(h, earlier["proposals"][0])).status_code == 201


async def test_conflicts_use_real_intervals_and_ignore_other_dates_and_zones(h):
    meeting, project = await scenario(h)
    await create(
        h,
        agenda_payload(
            scheduled_date=DAY, time_zone="UTC", start_time="11:00:00", end_time="12:00:00"
        ),
    )
    for changes in ({"scheduled_date": "2030-01-03"}, {"time_zone": "America/Santiago"}):
        await create(
            h,
            agenda_payload(
                **{
                    "scheduled_date": DAY,
                    "time_zone": "UTC",
                    "start_time": "09:00:00",
                    "end_time": "11:00:00",
                    **changes,
                }
            ),
        )
    response = await h.client.get(
        PATH + "/conflicts", headers=h.owner.headers, params={"date": DAY, "time_zone": "UTC"}
    )
    result = response.json()
    assert len(result["conflicts"]) == 1
    conflict = result["conflicts"][0]
    assert {conflict["first_id"], conflict["second_id"]} == {meeting["id"], project["id"]}
    assert (conflict["start_time"], conflict["end_time"]) == ("09:00:00", "11:00:00")


@pytest.mark.parametrize(
    "changes", ["duplicate", "unknown_preference", "unknown_habit", "invalid_habit_end"]
)
async def test_selection_and_habit_block_validation(h, changes):
    _, project = await scenario(h)
    request = request_for([project])
    expected = 422
    if changes == "duplicate":
        request["movable_item_ids"] *= 2
    elif changes == "unknown_preference":
        request["preferred_starts"] = [{"agenda_item_id": str(uuid4()), "start_time": "12:00:00"}]
    elif changes == "unknown_habit":
        request["habit_blocks"] = [{"habit_id": str(uuid4()), "end_time": "12:00:00"}]
        expected = 404
    else:
        habit = (
            await h.client.post(
                "/api/v1/habits",
                headers=h.owner.headers,
                json=habit_payload(time_zone="UTC", scheduled_time="11:00:00"),
            )
        ).json()
        request["habit_blocks"] = [{"habit_id": habit["id"], "end_time": "11:00:00"}]
    response = await h.client.post(
        PATH + "/replanning/preview", headers=h.owner.headers, json=request
    )
    assert response.status_code == expected


@pytest.mark.parametrize(
    "change", ["new", "move_fixed", "archive", "complete", "position", "habit"]
)
async def test_stale_proposals_reject_all_changes_without_mutation(h, change):
    meeting, project = await scenario(h)
    proposal = (await preview(h, request_for([project])))["proposals"][0]
    url = (
        PATH
        + "/items/"
        + (project["id"] if change in {"archive", "complete", "position"} else meeting["id"])
    )
    if change == "new":
        await create(
            h,
            agenda_payload(
                scheduled_date=DAY, time_zone="UTC", start_time="12:00:00", end_time="13:00:00"
            ),
        )
    elif change == "habit":
        await h.client.post(
            "/api/v1/habits",
            headers=h.owner.headers,
            json=habit_payload(time_zone="UTC", scheduled_time="12:00:00"),
        )
    elif change == "archive":
        await h.client.delete(url, headers=h.owner.headers)
    else:
        patch = (
            {"is_completed": True}
            if change == "complete"
            else {"position": 3}
            if change == "position"
            else {"start_time": "10:00:00", "end_time": "12:00:00"}
        )
        await h.client.patch(url, headers=h.owner.headers, json=patch)
    before = snapshot(h.store)
    assert (await apply(h, proposal)).status_code == 409
    assert snapshot(h.store) == before and not h.store.dirty


@pytest.mark.parametrize(
    "field,value",
    [
        ("start_time", "12:00:00"),
        ("end_time", "14:00:00"),
        ("time_zone", "America/Santiago"),
        ("scheduled_date", "2030-01-03"),
    ],
)
async def test_signed_proposal_tampering_is_rejected(h, field, value):
    _, project = await scenario(h)
    proposal = (await preview(h, request_for([project])))["proposals"][0]
    proposal["moves"][0][field] = value
    before = snapshot(h.store)
    assert (await apply(h, proposal)).status_code == 409
    assert snapshot(h.store) == before


async def test_foreign_and_missing_ids_indistinguishable_and_token_owner_bound(h):
    _, project = await scenario(h)
    responses = []
    for resource_id in (project["id"], str(uuid4())):
        responses.append(
            await h.client.post(
                PATH + "/replanning/preview",
                headers=h.owners[1].headers,
                json=request_for([{"id": resource_id}]),
            )
        )
    assert [r.status_code for r in responses] == [404, 404]
    assert responses[0].json() == responses[1].json()
    proposal = (await preview(h, request_for([project])))["proposals"][0]
    assert (await apply(h, proposal, headers=h.owners[1].headers)).status_code == 404
    foreign = await h.client.get(
        PATH + "/conflicts", headers=h.owners[1].headers, params={"date": DAY, "time_zone": "UTC"}
    )
    assert foreign.json()["conflicts"] == []


@pytest.mark.parametrize(
    "kind",
    [
        "completed",
        "archived",
        "past",
        "started",
        "unscheduled",
        "other_zone",
        "task_completed",
        "goal_archived",
    ],
)
async def test_only_explicit_active_future_scheduled_items_are_eligible(h, kind, monkeypatch):
    _, project = await scenario(h)
    url = PATH + "/items/" + project["id"]
    if kind in {"task_completed", "goal_archived"}:
        goal = await create_goal(h)
        task = await create_task(h, goal)
        project = await create(
            h,
            planning_payload(
                task,
                scheduled_date=DAY,
                time_zone="UTC",
                start_time="09:00:00",
                end_time="11:00:00",
            ),
        )
        if kind == "task_completed":
            await h.client.patch(
                f"/api/v1/goals/{goal['id']}/tasks/{task['id']}",
                headers=h.owner.headers,
                json={"is_completed": True},
            )
        else:
            await h.client.delete(f"/api/v1/goals/{goal['id']}", headers=h.owner.headers)
    elif kind == "archived":
        await h.client.delete(url, headers=h.owner.headers)
    elif kind in {"past", "started"}:
        now = (
            datetime(2030, 1, 3, 0, tzinfo=UTC)
            if kind == "past"
            else datetime(2030, 1, 2, 9, tzinfo=UTC)
        )
        monkeypatch.setattr(planning, "utc_now", lambda: now)
    else:
        patch = (
            {"is_completed": True}
            if kind == "completed"
            else {"start_time": None, "end_time": None}
            if kind == "unscheduled"
            else {"time_zone": "America/Santiago"}
        )
        await h.client.patch(url, headers=h.owner.headers, json=patch)
    response = await h.client.post(
        PATH + "/replanning/preview", headers=h.owner.headers, json=request_for([project])
    )
    assert response.status_code == 409


async def test_expiry_and_time_passage_after_preview_are_safe(h, monkeypatch):
    _, project = await scenario(h)
    proposal = (await preview(h, request_for([project])))["proposals"][0]
    monkeypatch.setattr(planning, "utc_now", lambda: NOW + timedelta(minutes=15))
    assert (await apply(h, proposal)).status_code == 409
    monkeypatch.setattr(planning, "utc_now", lambda: datetime(2030, 1, 2, 8, 59, tzinfo=UTC))
    proposal = (await preview(h, request_for([project])))["proposals"][0]
    monkeypatch.setattr(planning, "utc_now", lambda: datetime(2030, 1, 2, 9, tzinfo=UTC))
    assert (await apply(h, proposal)).status_code == 409


async def test_no_options_fixed_conflicts_and_habit_durations_are_explicit(h):
    _, project = await scenario(h)
    no_room = await preview(h, request_for([project], window_end="12:00:00"))
    assert no_room["status"] == "unavailable" and no_room["reason"] == "no_available_schedule"
    choice = await preview(
        h,
        request_for(
            [project],
            preferred_starts=[{"agenda_item_id": project["id"], "start_time": "10:00:00"}],
        ),
    )
    assert choice["proposals"] == []
    habit = (
        await h.client.post(
            "/api/v1/habits",
            headers=h.owner.headers,
            json=habit_payload(time_zone="UTC", scheduled_time="11:00:00"),
        )
    ).json()
    unknown = await preview(h, request_for([project]))
    assert unknown["reason"] == "habit_duration_required" and unknown["unresolved_habit_ids"] == [
        habit["id"]
    ]
    explicit = await preview(
        h, request_for([project], habit_blocks=[{"habit_id": habit["id"], "end_time": "12:00:00"}])
    )
    assert explicit["proposals"][0]["moves"][0]["start_time"] == "12:00:00"
    assert (await apply(h, explicit["proposals"][0])).status_code == 201
    await create(
        h,
        agenda_payload(
            scheduled_date=DAY, time_zone="UTC", start_time="09:00:00", end_time="11:00:00"
        ),
    )
    fixed = await preview(
        h, request_for([project], habit_blocks=[{"habit_id": habit["id"], "end_time": "12:00:00"}])
    )
    assert fixed["reason"] == "fixed_conflicts"


@pytest.mark.parametrize(
    "patch",
    [
        {"movable_item_ids": []},
        {"window_end": "08:00:00"},
        {"window_start": "23:00:00"},
        {"window_start": "08:00:00Z"},
        {"time_zone": "Mars/Olympus"},
        {"max_proposals": 6},
        {"slot_step_minutes": 0},
        {"title": "PRIVATE_CONTENT"},
        {"profile_id": str(uuid4())},
    ],
)
async def test_invalid_requests_are_422_without_writes_or_private_echo(h, patch):
    _, project = await scenario(h)
    before = snapshot(h.store)
    response = await h.client.post(
        PATH + "/replanning/preview", headers=h.owner.headers, json=request_for([project], **patch)
    )
    assert response.status_code == 422 and "PRIVATE_CONTENT" not in response.text
    assert snapshot(h.store) == before


@pytest.mark.parametrize("status", [429, 503])
async def test_planning_rate_limits_and_write_protection(h, monkeypatch, status):
    _, project = await scenario(h)
    proposal = (await preview(h, request_for([project])))["proposals"][0]
    limiter = AsyncMock(side_effect=AppError(status, "rate_limit_unavailable", "Unavailable"))
    monkeypatch.setattr("app.api.rate_limits.enforce_rate_limit", limiter)
    for method, path, body, scope in (
        ("GET", "/conflicts?date=" + DAY + "&time_zone=UTC", None, "agenda-plan"),
        ("POST", "/replanning/preview", request_for([project]), "agenda-plan"),
        (
            "POST",
            "/replanning/apply",
            {"client_application_id": str(uuid4()), "proposal": proposal},
            "agenda-write",
        ),
    ):
        response = await h.client.request(
            method, PATH + path, headers=h.owner.headers, **({"json": body} if body else {})
        )
        assert response.status_code == status
        assert limiter.call_args.kwargs["scope"] == scope


def test_openapi_planning_security_private_contract_and_responses():
    schema = app.openapi()
    for method, path in (
        ("get", "/conflicts"),
        ("post", "/replanning/preview"),
        ("post", "/replanning/apply"),
    ):
        operation = schema["paths"][PATH + path][method]
        assert operation["security"] == [{"HTTPBearer": []}]
        assert {"401", "404", "409", "422", "429", "503"} <= operation["responses"].keys()
    assert {"200", "201"} <= schema["paths"][PATH + "/replanning/apply"]["post"]["responses"].keys()
    for name in (
        "PlanningRequest-Input",
        "PlanningRequest-Output",
        "ReplanApply",
        "ReplanProposal-Input",
        "ReplanProposal-Output",
        "ReplanApplicationRead",
    ):
        component = schema["components"]["schemas"][name]
        assert component["additionalProperties"] is False
        assert (
            not {"profile_id", "creation_fingerprint", "title", "description"}
            & component["properties"].keys()
        )


@pytest.mark.parametrize(
    "method,path",
    [
        ("GET", "/conflicts?date=" + DAY + "&time_zone=UTC"),
        ("POST", "/replanning/preview"),
        ("POST", "/replanning/apply"),
    ],
)
async def test_invalid_session_cannot_read_plan_or_apply(h, method, path):
    before = snapshot(h.store)
    response = await h.client.request(
        method,
        PATH + path,
        headers={"Authorization": "Bearer invalid_session"},
        **({"json": {}} if method == "POST" else {}),
    )
    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    assert snapshot(h.store) == before
