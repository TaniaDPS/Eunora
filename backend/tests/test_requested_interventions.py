"""Manual requests persist real responses, without creating detector evidence."""

from datetime import timedelta
from uuid import uuid4

import pytest
from sqlalchemy import func, select

from app.domain.requested_interventions import PRESET_MESSAGES
from app.models import AcceptanceShadow, UsageMetric
from app.schemas.mvp import RequestedInterventionCreate
from tests.test_general_usage_rules import h as h
from tests.test_general_usage_rules import submit
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/interventions"


def count(store, model):
    return store.scalar(select(func.count()).select_from(model))


@pytest.mark.parametrize("key", PRESET_MESSAGES)
def test_catalog_accepts_every_intention(key):
    body = RequestedInterventionCreate(client_request_id=uuid4(), statement_key=key)
    assert body.statement_key == key


async def test_request_real_history_delivery_and_feedback(h):
    metric = await submit(h, seconds=120)
    assert metric["intervention"] is None
    before = (count(h.store, UsageMetric), count(h.store, AcceptanceShadow))
    h.pref.notifications_enabled = True
    h.store.commit()
    body = {
        "client_request_id": str(uuid4()),
        "statement_key": "eunora.rest.recover_energy.v1",
    }
    result = await h.client.post(f"{PATH}/requested", headers=h.owner.headers, json=body)
    assert result.status_code == 201, result.text
    row = result.json()
    assert row["usage_metric_id"] == metric["metric"]["id"]
    assert row["strategy_name"] == "user_requested"
    assert row["message"] == PRESET_MESSAGES[body["statement_key"]]
    assert row["recommended_action"]["exercise_id"] == "screenBreak"
    assert row["delivery"] is None
    replay = await h.client.post(f"{PATH}/requested", headers=h.owner.headers, json=body)
    assert replay.json() == row
    detail = f"{PATH}/{row['id']}"
    params = {"deliverable_only": True, "delivery_channel": "android"}
    ready = await h.client.get(detail, headers=h.owner.headers, params=params)
    assert ready.status_code == 200, ready.text
    assert ready.json()["delivery"]["channel"] == "android"
    other = await h.client.get(detail, headers=h.owners[1].headers)
    assert other.status_code == 404
    due = h.clock.now.return_value + timedelta(minutes=10)
    postponed = await h.client.post(
        f"{detail}/responses",
        headers=h.owner.headers,
        json={
            "client_response_id": str(uuid4()),
            "action": "postponed",
            "postponed_until": due.isoformat(),
        },
    )
    assert postponed.status_code == 200, postponed.text
    assert (await h.client.get(detail, headers=h.owner.headers, params=params)).status_code == 404
    h.clock.now.return_value = due
    assert (await h.client.get(detail, headers=h.owner.headers, params=params)).status_code == 200
    accepted = await h.client.post(
        f"{detail}/responses",
        headers=h.owner.headers,
        json={"client_response_id": str(uuid4()), "action": "accepted"},
    )
    assert accepted.status_code == 200, accepted.text
    feedback = await h.client.put(
        f"{detail}/feedback",
        headers=h.owner.headers,
        json={"rating": "useful", "false_positive": False},
    )
    assert feedback.status_code == 200, feedback.text
    assert (count(h.store, UsageMetric), count(h.store, AcceptanceShadow)) == before
    history = await h.client.get(detail, headers=h.owner.headers)
    assert history.json()["status"] == "accepted"


async def test_request_does_not_enable_notifications_or_invent_presets(h):
    body = {"client_request_id": str(uuid4()), "statement_key": "eunora.focus_study.one_thing.v1"}
    h.pref.notifications_enabled = False
    h.store.commit()
    await submit(h, seconds=120)
    result = await h.client.post(f"{PATH}/requested", headers=h.owner.headers, json=body)
    assert result.status_code == 201
    row = result.json()
    assert row["recommended_action"]["exercise_id"] == "breathing"
    assert (
        await h.client.get(
            f"{PATH}/{row['id']}",
            headers=h.owner.headers,
            params={"deliverable_only": True, "delivery_channel": "android"},
        )
    ).status_code == 404
    invalid = await h.client.post(
        f"{PATH}/requested",
        headers=h.owner.headers,
        json={"client_request_id": str(uuid4()), "statement_key": "fake"},
    )
    assert invalid.status_code == 422


async def test_request_requires_unused_metric(h):
    body = {"client_request_id": str(uuid4()), "statement_key": "eunora.rest.make_space.v1"}
    result = await h.client.post(f"{PATH}/requested", headers=h.owner.headers, json=body)
    assert result.status_code == 409, result.text
    assert result.json()["error"]["code"] == "no_available_usage_metric"
    metric = await submit(h, seconds=120)
    assert metric["intervention"] is None
    first = await h.client.post(f"{PATH}/requested", headers=h.owner.headers, json=body)
    assert first.status_code == 201, first.text
    body["client_request_id"] = str(uuid4())
    second = await h.client.post(f"{PATH}/requested", headers=h.owner.headers, json=body)
    assert second.status_code == 409, second.text


async def test_manual_does_not_consume_automatic_generation_quota(h):
    h.pref.max_per_24_hours = 1
    await submit(h, seconds=120)
    body = {"client_request_id": str(uuid4()), "statement_key": "eunora.rest.make_space.v1"}
    result = await h.client.post(f"{PATH}/requested", headers=h.owner.headers, json=body)
    assert result.status_code == 201, result.text
    result = await submit(h, category="video", seconds=180)
    assert result["intervention"] is not None
    assert result["intervention"]["strategy_name"] == "rules"


async def test_request_can_use_an_older_unused_metric(h):
    metric = await submit(h, seconds=120)
    assert metric["intervention"] is None
    h.clock.now.return_value += timedelta(minutes=20)
    body = {"client_request_id": str(uuid4()), "statement_key": "eunora.rest.make_space.v1"}
    result = await h.client.post(f"{PATH}/requested", headers=h.owner.headers, json=body)
    assert result.status_code == 201, result.text
    assert result.json()["usage_metric_id"] == metric["metric"]["id"]
