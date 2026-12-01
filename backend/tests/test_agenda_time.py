from datetime import UTC, datetime, time
from uuid import UUID

import pytest

from app.models import AgendaItem
from app.services import agenda_planning
from tests.test_agenda import PATH, agenda_payload, create
from tests.test_goals import h as h
from tests.test_habits import habit_payload
from tests.test_owner_isolation import owners_client as owners_client


@pytest.mark.parametrize(
    "day,start,end",
    [
        ("2026-03-08", "02:10:00", "02:40:00"),  # nonexistent
        ("2026-11-01", "01:10:00", "01:40:00"),  # ambiguous
        ("2026-03-08", "01:30:00", "03:30:00"),  # elapsed != wall duration
        ("2026-11-01", "00:30:00", "02:30:00"),
    ],
)
async def test_create_rejects_unsupported_clock_change_without_persisting(h, day, start, end):
    payload = agenda_payload(
        scheduled_date=day, time_zone="America/New_York", start_time=start, end_time=end
    )
    response = await h.client.post(PATH + "/items", headers=h.owner.headers, json=payload)
    assert response.status_code == 422
    rows = (await h.client.get(PATH + "/items", headers=h.owner.headers)).json()
    assert rows == []


@pytest.mark.parametrize(
    "original,changed,zone,start,end",
    [
        ("9999-12-30", "9999-12-31", "America/New_York", "22:00:00", "23:00:00"),
        ("0001-01-02", "0001-01-01", "Asia/Tokyo", "00:00:00", "01:00:00"),
    ],
)
async def test_calendar_boundary_overflow_is_controlled_for_create_patch_and_preview(
    h, original, changed, zone, start, end
):
    payload = agenda_payload(scheduled_date=changed, time_zone=zone, start_time=start, end_time=end)
    rejected = await h.client.post(PATH + "/items", headers=h.owner.headers, json=payload)
    assert rejected.status_code == 422
    item = await create(h, {**payload, "scheduled_date": original})
    url = PATH + "/items/" + item["id"]
    rejected = await h.client.patch(url, headers=h.owner.headers, json={"scheduled_date": changed})
    assert rejected.status_code == 422
    rejected = await h.client.post(
        PATH + "/replanning/preview",
        headers=h.owner.headers,
        json={
            "date": changed,
            "time_zone": zone,
            "window_start": start,
            "window_end": end,
            "movable_item_ids": [item["id"]],
        },
    )
    assert rejected.status_code == 422
    assert (await h.client.get(url, headers=h.owner.headers)).json() == item


async def test_patch_validates_merged_date_zone_and_times_atomically(h):
    item = await create(
        h,
        agenda_payload(
            scheduled_date="2026-03-07",
            time_zone="America/New_York",
            start_time="02:10:00",
            end_time="02:40:00",
        ),
    )
    url = PATH + "/items/" + item["id"]
    failed = await h.client.patch(
        url, headers=h.owner.headers, json={"scheduled_date": "2026-03-08"}
    )
    assert failed.status_code == 422
    assert (await h.client.get(url, headers=h.owner.headers)).json() == item
    repaired = await h.client.patch(
        url,
        headers=h.owner.headers,
        json={"scheduled_date": "2026-03-08", "start_time": "03:10:00", "end_time": "03:40:00"},
    )
    assert repaired.status_code == 200
    assert repaired.json()["start_time"] == "03:10:00"


async def test_legacy_ambiguous_row_remains_readable_and_can_be_repaired(h):
    item = await create(h, agenda_payload(time_zone="America/New_York"))
    stored = h.store.get(AgendaItem, UUID(item["id"]))
    stored.scheduled_date = datetime(2026, 11, 1).date()
    stored.start_time, stored.end_time = time(1, 10), time(1, 40)
    url = PATH + "/items/" + item["id"]
    assert (await h.client.get(url, headers=h.owner.headers)).status_code == 200
    rejected = await h.client.patch(url, headers=h.owner.headers, json={"is_completed": True})
    assert rejected.status_code == 422
    fixed = await h.client.patch(
        url, headers=h.owner.headers, json={"start_time": "03:10:00", "end_time": "03:40:00"}
    )
    assert fixed.status_code == 200
    assert fixed.json()["completed_at"] is None


async def test_replanning_rejects_clock_change_window_without_moving_items(h, monkeypatch):
    monkeypatch.setattr(agenda_planning, "utc_now", lambda: datetime(2026, 1, 1, tzinfo=UTC))
    item = await create(
        h,
        agenda_payload(
            scheduled_date="2026-11-01",
            time_zone="America/New_York",
            start_time="03:00:00",
            end_time="04:00:00",
        ),
    )
    response = await h.client.post(
        PATH + "/replanning/preview",
        headers=h.owner.headers,
        json={
            "date": "2026-11-01",
            "time_zone": "America/New_York",
            "window_start": "00:00:00",
            "window_end": "06:00:00",
            "movable_item_ids": [item["id"]],
        },
    )
    assert response.status_code == 422
    assert (
        await h.client.get(PATH + "/items/" + item["id"], headers=h.owner.headers)
    ).json() == item


@pytest.mark.parametrize("habit", [False, True])
async def test_preview_checks_legacy_items_and_explicit_habit_ends(h, monkeypatch, habit):
    monkeypatch.setattr(agenda_planning, "utc_now", lambda: datetime(2026, 1, 1, tzinfo=UTC))
    item = await create(
        h,
        agenda_payload(
            scheduled_date="2026-11-01",
            time_zone="America/New_York",
            start_time="03:00:00",
            end_time="04:00:00",
        ),
    )
    blocks = []
    if habit:
        response = await h.client.post(
            "/api/v1/habits",
            headers=h.owner.headers,
            json=habit_payload(time_zone="America/New_York", scheduled_time="01:10:00"),
        )
        assert response.status_code == 201
        blocks = [{"habit_id": response.json()["id"], "end_time": "01:40:00"}]
    else:
        legacy = await create(h, agenda_payload(time_zone="America/New_York"))
        stored = h.store.get(AgendaItem, UUID(legacy["id"]))
        stored.scheduled_date = datetime(2026, 11, 1).date()
        stored.start_time, stored.end_time = time(1, 10), time(1, 40)
    response = await h.client.post(
        PATH + "/replanning/preview",
        headers=h.owner.headers,
        json={
            "date": "2026-11-01",
            "time_zone": "America/New_York",
            "window_start": "03:00:00",
            "window_end": "08:00:00",
            "movable_item_ids": [item["id"]],
            "habit_blocks": blocks,
        },
    )
    assert response.status_code == 422
    assert (
        await h.client.get(PATH + "/items/" + item["id"], headers=h.owner.headers)
    ).json() == item
