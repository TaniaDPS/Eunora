from datetime import UTC, date, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from app.main import app
from app.models import Habit, HabitCompletion
from app.services import habits
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/habits"
NOW = datetime(2026, 10, 29, 1, 30, tzinfo=UTC)
TODAY = date(2026, 10, 29)


def habit_payload(**changes):
    return {
        "client_habit_id": str(uuid4()),
        "label_kind": "preset",
        "label_key": "wellbeing.read_book.v1",
        "frequency_type": "daily",
        "time_zone": "UTC",
        **changes,
    }


def completion_payload(day=TODAY, **changes):
    return {"client_completion_id": str(uuid4()), "completed_on": day.isoformat(), **changes}


@pytest.fixture
def h(owners_client, monkeypatch):
    clock = Mock()
    clock.now.return_value = NOW
    monkeypatch.setattr(habits, "datetime", clock)
    return SimpleNamespace(**vars(owners_client), owner=owners_client.owners[0])


async def create(h, body=None):
    response = await h.client.post(PATH, headers=h.owner.headers, json=body or habit_payload())
    assert response.status_code == 201, response.text
    return response.json()


async def complete(h, habit, body=None):
    return await h.client.post(
        f"{PATH}/{habit['id']}/completions",
        headers=h.owner.headers,
        json=body or completion_payload(),
    )


@pytest.mark.parametrize(
    "config,target",
    [
        ({}, 7),
        ({"frequency_type": "specific_days", "days_of_week": [7, 1, 3]}, 3),
        ({"frequency_type": "times_per_week", "times_per_week": 2}, 2),
    ],
)
async def test_creation_each_frequency_detail_and_optional_schedule(h, config, target):
    item = await create(h, habit_payload(**config))
    assert "profile_id" not in item
    assert "creation_fingerprint" not in item
    assert item["scheduled_time"] is None
    assert UUID(item["id"])
    assert (await h.client.get(f"{PATH}/{item['id']}", headers=h.owner.headers)).json() == item
    stored = h.store.get(Habit, UUID(item["id"]))
    assert stored.target_this_week == target
    if config.get("days_of_week"):
        assert item["days_of_week"] == [1, 3, 7]
    patch = await h.client.patch(
        f"{PATH}/{item['id']}",
        headers=h.owner.headers,
        json={"scheduled_time": "08:30:00", "time_zone": "America/Santiago"},
    )
    assert patch.status_code == 200
    assert patch.json()["scheduled_time"] == "08:30:00"


@pytest.mark.parametrize(
    "changes",
    [
        {"label_kind": "free"},
        {"label_key": None},
        {"label_key": ""},
        {"label_key": "a" * 65},
        {"label_key": "Salir a caminar"},
        {"label_key": "../secret"},
        {"label_key": "key\n"},
        {"label_kind": "custom_local"},
        {"frequency_type": "unknown"},
        {"days_of_week": []},
        {"times_per_week": 3},
        {"frequency_type": "specific_days"},
        {"frequency_type": "specific_days", "days_of_week": []},
        {"frequency_type": "specific_days", "days_of_week": [1, 1]},
        {"frequency_type": "specific_days", "days_of_week": [0]},
        {"frequency_type": "specific_days", "days_of_week": [8]},
        {"frequency_type": "specific_days", "days_of_week": [True]},
        {"frequency_type": "specific_days", "days_of_week": ["1"]},
        {"frequency_type": "specific_days", "days_of_week": [1], "times_per_week": 2},
        {"frequency_type": "times_per_week"},
        {"frequency_type": "times_per_week", "times_per_week": 0},
        {"frequency_type": "times_per_week", "times_per_week": 8},
        {"frequency_type": "times_per_week", "times_per_week": True},
        {"frequency_type": "times_per_week", "times_per_week": 3, "days_of_week": [1]},
        {"time_zone": "Mars/Olympus"},
        {"time_zone": "+03:00"},
        {"time_zone": "../UTC"},
        {"time_zone": "/etc/passwd"},
        {"scheduled_time": "08:00:00Z"},
        {"scheduled_time": "08:00:00-03:00"},
        {"scheduled_time": "25:00:00"},
    ],
)
async def test_invalid_config_returns_422_without_mutation(h, changes):
    response = await h.client.post(PATH, headers=h.owner.headers, json=habit_payload(**changes))
    assert response.status_code == 422
    assert h.store.scalar(select(func.count()).select_from(Habit)) == 0


@pytest.mark.parametrize(
    "field",
    [
        "name",
        "description",
        "habit_text",
        "profile_id",
        "created_at",
        "updated_at",
        "archived_at",
        "id",
        "extra",
    ],
)
async def test_private_fields_rejected_without_echo_or_logs_on_create_and_patch(h, field, caplog):
    item = await create(h)
    marker = "PRIVATE_HABIT_CONTENT_DO_NOT_ECHO"
    for method, url, body in (
        ("POST", PATH, habit_payload(**{field: marker})),
        ("PATCH", f"{PATH}/{item['id']}", {field: marker}),
    ):
        response = await h.client.request(method, url, headers=h.owner.headers, json=body)
        assert response.status_code == 422
        assert marker not in response.text
    assert marker not in caplog.text


async def test_habit_idempotency_uses_original_payload_after_edits_and_archive(h):
    body = habit_payload(frequency_type="specific_days", days_of_week=[3, 1])
    item = await create(h, body)
    replay = await h.client.post(
        PATH, headers=h.owner.headers, json={**body, "days_of_week": [1, 3]}
    )
    assert replay.status_code == 200
    assert replay.json() == item
    url = f"{PATH}/{item['id']}"
    edit = await h.client.patch(url, headers=h.owner.headers, json={"is_active": False})
    assert edit.status_code == 200
    assert (await h.client.delete(url, headers=h.owner.headers)).status_code == 204
    result = await h.client.post(PATH, headers=h.owner.headers, json=body)
    assert result.status_code == 200
    assert result.json()["archived_at"] is not None
    assert not result.json()["is_active"]
    conflict = await h.client.post(PATH, headers=h.owner.headers, json={**body, "is_active": False})
    assert conflict.status_code == 409
    assert h.store.scalar(select(func.count()).select_from(Habit)) == 1


async def test_list_filters_pagination_order_and_owner(h):
    ids = []
    for index in range(4):
        item = await create(h, habit_payload(is_active=index % 2 == 0))
        ids.append(item["id"])
    for state, expected in (("all", 4), ("active", 2), ("inactive", 2)):
        response = await h.client.get(
            PATH, headers=h.owner.headers, params={"state": state, "limit": 1}
        )
        assert response.status_code == 200
        assert response.headers["X-Total-Count"] == str(expected)
        assert response.headers["X-Limit"] == "1"
        assert response.headers["X-Offset"] == "0"
    rows = []
    for offset in (0, 2):
        page = await h.client.get(
            PATH, headers=h.owner.headers, params={"limit": 2, "offset": offset}
        )
        rows.extend(page.json())
    expected = h.store.scalars(
        select(Habit).order_by(Habit.created_at.desc(), Habit.id.desc())
    ).all()
    assert [row["id"] for row in rows] == [str(row.id) for row in expected]
    assert set(row["id"] for row in rows) == set(ids)
    assert (
        await h.client.get(PATH, headers=h.owner.headers, params={"state": "archived"})
    ).status_code == 422
    assert (await h.client.get(PATH, headers=h.owners[1].headers)).json() == []


async def test_patch_validates_merged_state_atomically_and_preserves_completions(h):
    item = await create(h)
    saved = (await complete(h, item)).json()
    url = f"{PATH}/{item['id']}"
    for changes in (
        {"label_key": None},
        {"frequency_type": "specific_days"},
        {"is_active": False, "time_zone": "invalid"},
        {"time_zone": None},
        {"is_active": None},
        {"scheduled_time": "08:30:00+01:00"},
    ):
        response = await h.client.patch(url, headers=h.owner.headers, json=changes)
        assert response.status_code == 422
        assert (await h.client.get(url, headers=h.owner.headers)).json() == item
    changes = {
        "frequency_type": "specific_days",
        "days_of_week": [1],
        "label_kind": "custom_local",
        "label_key": None,
        "time_zone": "Asia/Tokyo",
    }
    response = await h.client.patch(url, headers=h.owner.headers, json=changes)
    assert response.status_code == 200
    assert response.json()["days_of_week"] == [1]
    history = await h.client.get(url + "/completions", headers=h.owner.headers)
    assert history.json() == [saved]
    assert (
        await h.client.patch(url, headers=h.owner.headers, json={"is_active": False})
    ).status_code == 200
    assert (
        await complete(h, item, completion_payload(TODAY - timedelta(days=1)))
    ).status_code == 409
    assert (
        await h.client.patch(url, headers=h.owner.headers, json={"is_active": True})
    ).status_code == 200


async def test_completion_replay_conflicts_duplicates_unmark_and_archive(h):
    item = await create(h, habit_payload(frequency_type="specific_days", days_of_week=[1]))
    body = completion_payload()  # Thursday is deliberately not scheduled.
    response = await complete(h, item, body)
    assert response.status_code == 201
    saved = response.json()
    assert "profile_id" not in saved
    assert (await complete(h, item, body)).json() == saved
    assert (await complete(h, item, body)).status_code == 200
    assert (await complete(h, item)).status_code == 409
    assert (await complete(h, item, {**body, "completed_on": "2026-10-28"})).status_code == 409
    other = await create(h)
    assert (await complete(h, other, body)).status_code == 409
    url = f"{PATH}/{item['id']}"
    assert (await h.client.delete(url, headers=h.owner.headers)).status_code == 204
    h.store.expire_all()
    archived = (await h.client.get(url, headers=h.owner.headers)).json()
    assert archived["archived_at"] is not None
    assert (await h.client.delete(url, headers=h.owner.headers)).status_code == 204
    h.store.expire_all()
    assert (await h.client.get(url, headers=h.owner.headers)).json() == archived
    assert (await complete(h, item, body)).status_code == 200
    assert (
        await complete(h, item, completion_payload(TODAY - timedelta(days=1)))
    ).status_code == 409
    assert (
        await h.client.patch(url, headers=h.owner.headers, json={"is_active": True})
    ).status_code == 409
    assert (await h.client.get(url + "/completions", headers=h.owner.headers)).json() == [saved]
    for _ in range(2):
        deleted = await h.client.delete(url + "/completions/2026-10-29", headers=h.owner.headers)
        assert deleted.status_code == 204
        assert not deleted.content
    assert (await h.client.get(url + "/completions", headers=h.owner.headers)).json() == []


@pytest.mark.parametrize(
    "zone,day,status",
    [
        ("America/Santiago", "2026-10-28", 201),
        ("America/Santiago", "2026-10-29", 422),
        ("Asia/Tokyo", "2026-10-29", 201),
        ("Asia/Tokyo", "2026-10-30", 422),
        ("UTC", "2026-10-30", 422),
    ],
)
async def test_future_dates_respect_habit_iana_zone(h, zone, day, status):
    item = await create(h, habit_payload(time_zone=zone))
    result = await complete(h, item, completion_payload(date.fromisoformat(day)))
    assert result.status_code == status


async def test_history_range_pagination_and_order(h):
    item = await create(h)
    for n in range(4):
        assert (
            await complete(h, item, completion_payload(TODAY - timedelta(days=n)))
        ).status_code == 201
    url = f"{PATH}/{item['id']}/completions"
    result = await h.client.get(
        url,
        headers=h.owner.headers,
        params={
            "from": "2026-10-27",
            "to": "2026-10-29",
            "limit": 2,
            "offset": 1,
        },
    )
    assert result.status_code == 200
    assert result.headers["X-Total-Count"] == "3"
    assert [row["completed_on"] for row in result.json()] == ["2026-10-28", "2026-10-27"]
    for params in (
        {"from": "2026-10-30", "to": "2026-10-29"},
        {"from": "2020-01-01", "to": "2026-01-01"},
        {"from": "bad"},
        {"to": "0001-01-01"},
        {"limit": 101},
    ):
        assert (await h.client.get(url, headers=h.owner.headers, params=params)).status_code == 422


async def test_daily_summary_scheduled_flexible_offday_weekly_and_archived(h):
    url = PATH + "/daily-summary"
    params = {"date": "2026-10-29"}
    empty = await h.client.get(url, headers=h.owner.headers, params=params)
    assert empty.status_code == 200
    assert (empty.json()["total_habits"], empty.json()["completion_percentage"]) == (0, 0)
    daily = await create(h)
    specific = await create(h, habit_payload(frequency_type="specific_days", days_of_week=[4]))
    flexible = await create(h, habit_payload(frequency_type="times_per_week", times_per_week=2))
    inactive = await create(h, habit_payload(is_active=False))
    archived = await create(h)
    assert (
        await h.client.delete(f"{PATH}/{archived['id']}", headers=h.owner.headers)
    ).status_code == 204
    await complete(h, daily)
    await complete(
        h, specific, completion_payload(date(2026, 10, 27))
    )  # Off-day counts in the week.
    await complete(
        h, flexible, completion_payload(date(2026, 10, 25))
    )  # Previous ISO week excluded.
    await complete(h, flexible, completion_payload(date(2026, 10, 26)))
    data = (await h.client.get(url, headers=h.owner.headers, params=params)).json()
    assert (data["total_habits"], data["completed_habits"], data["completion_percentage"]) == (
        3,
        1,
        33,
    )
    rows = {row["id"]: row for row in data["scheduled_habits"] + data["flexible_habits"]}
    assert rows[daily["id"]]["completed_on_date"]
    assert not rows[specific["id"]]["completed_on_date"]
    assert rows[specific["id"]]["completed_this_week"] == 1
    assert rows[specific["id"]]["target_this_week"] == 1
    assert rows[flexible["id"]]["completed_this_week"] == 1
    assert rows[flexible["id"]]["target_this_week"] == 2
    assert inactive["id"] not in rows and archived["id"] not in rows
    offday = (
        await h.client.get(url, headers=h.owner.headers, params={"date": "2026-10-27"})
    ).json()
    assert offday["total_habits"] == 2
    assert (await h.client.get(url, headers=h.owners[1].headers, params=params)).json()[
        "total_habits"
    ] == 0
    for bad in ("invalid", "9999-12-31"):
        assert (
            await h.client.get(url, headers=h.owner.headers, params={"date": bad})
        ).status_code == 422


async def test_iso_week_crosses_calendar_year_without_fabricating_completions(h):
    item = await create(h)
    for day in (date(2020, 12, 27), date(2020, 12, 28), date(2021, 1, 3), date(2021, 1, 4)):
        await complete(h, item, completion_payload(day))
    summary = await h.client.get(
        PATH + "/daily-summary", headers=h.owner.headers, params={"date": "2021-01-01"}
    )
    row = summary.json()["scheduled_habits"][0]
    assert row["completed_this_week"] == 2
    assert not row["completed_on_date"]


@pytest.mark.parametrize(
    "method,suffix,body",
    [
        ("GET", "", None),
        ("PATCH", "", {"is_active": False}),
        ("DELETE", "", None),
        ("GET", "/completions", None),
        ("POST", "/completions", completion_payload()),
        ("DELETE", "/completions/2026-10-29", None),
    ],
)
async def test_foreign_and_missing_habits_return_identical_404(h, method, suffix, body):
    item = await create(h)
    responses = [
        await h.client.request(
            method,
            f"{PATH}/{key}{suffix}",
            headers=h.owners[1].headers,
            **({"json": body} if body is not None else {}),
        )
        for key in (item["id"], str(uuid4()))
    ]
    assert [response.status_code for response in responses] == [404, 404]
    assert responses[0].json() == responses[1].json()


async def test_database_protects_composite_owner_date_client_and_profile_cascade(h):
    item = await create(h)
    saved = (await complete(h, item)).json()
    for changes in (
        {"profile_id": h.owners[1].profile_id},
        {},
        {
            "completed_on": TODAY - timedelta(days=1),
            "client_completion_id": UUID(saved["client_completion_id"]),
        },
    ):
        values = {
            "habit_id": UUID(item["id"]),
            "profile_id": h.owner.profile_id,
            "client_completion_id": uuid4(),
            "completed_on": TODAY,
            **changes,
        }
        h.store.add(HabitCompletion(**values))
        with pytest.raises(IntegrityError):
            h.store.commit()
        h.store.rollback()
    await h.client.delete("/api/v1/profiles/me", headers=h.owner.headers)
    assert h.store.scalar(select(func.count()).select_from(Habit)) == 0
    assert h.store.scalar(select(func.count()).select_from(HabitCompletion)) == 0


def test_openapi_includes_nine_secured_routes_and_safe_contracts():
    schema = app.openapi()
    operations = [
        (path, operation)
        for path, value in schema["paths"].items()
        if path.startswith(PATH)
        for operation in value.values()
    ]
    assert len(operations) == 9
    assert all(op["security"] == [{"HTTPBearer": []}] for _, op in operations)
    for name in (
        "HabitCreate",
        "HabitPatch",
        "HabitRead",
        "HabitCompletionCreate",
        "HabitCompletionRead",
    ):
        props = schema["components"]["schemas"][name]
        assert props["additionalProperties"] is False
        assert not {"profile_id", "name", "description", "habit_text"} & props["properties"].keys()
        assert ("title" in props["properties"]) == ("Completion" not in name)
        assert ("title_if_missing" in props["properties"]) == (name == "HabitPatch")
    assert "title" in schema["components"]["schemas"]["DailyHabit"]["properties"]
    for path in (PATH, PATH + "/{habit_id}/completions"):
        assert {"200", "201", "409", "422"} <= schema["paths"][path]["post"]["responses"].keys()
        assert "X-Total-Count" in schema["paths"][path]["get"]["responses"]["200"]["headers"]
