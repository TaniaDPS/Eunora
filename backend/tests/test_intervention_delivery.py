"""BE-3 HTTP contract and history/notification separation, with real SQL filters."""

from datetime import UTC, datetime, time, timedelta
from uuid import UUID, uuid4

import pytest
from sqlalchemy import func, select

from app.core.config import settings
from app.domain.enums import DetectionContextType, FocusOutcome, InterventionStatus
from app.models import Intervention, InterventionResponseEvent
from tests.test_focus_contract import focus_payload
from tests.test_general_usage_rules import BASE, PREFERENCES, event, rest, submit
from tests.test_general_usage_rules import h as h
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/interventions"


async def eligible(h, alert, **params):
    return await h.client.get(
        f"{PATH}/{alert['id']}",
        headers=h.owner.headers,
        params={"deliverable_only": True, **params},
    )


async def test_lost_post_response_recovers_same_occurrence_without_receipts(h):
    cid = str(uuid4())
    first = await submit(h, seconds=300, client_metric_id=cid)
    alert = first["intervention"]
    assert alert["delivery"] is None  # POST, even 201, never authorizes a notification.
    direct = await eligible(h, alert)
    assert direct.status_code == 200, direct.text
    snapshot = direct.json()["delivery"]
    now = h.clock.now.return_value
    assert snapshot == {
        "contract_version": "intervention-delivery-v1",
        "channel": "in_app",
        "occurrence_key": f"intervention:{alert['id']}:{int(now.timestamp() * 1000)}",
        "checked_at": now.isoformat().replace("+00:00", "Z"),
        "expires_at": (now + timedelta(seconds=60)).isoformat().replace("+00:00", "Z"),
    }
    assert direct.headers["Cache-Control"] == "no-store"
    page = await h.client.get(
        PATH, headers=h.owner.headers, params={"deliverable_only": True, "limit": 1}
    )
    assert page.json() == [direct.json()] and page.headers["X-Total-Count"] == "1"
    replay = await submit(h, seconds=300, client_metric_id=cid)
    assert replay["replayed"] and replay["intervention"] == alert
    h.store.expire_all()
    h.clock.now.return_value += timedelta(seconds=10)
    later = (await eligible(h, alert)).json()["delivery"]
    assert later["occurrence_key"] == snapshot["occurrence_key"]
    assert later["checked_at"] != snapshot["checked_at"]
    assert (
        h.store.scalar(
            select(func.count())
            .select_from(InterventionResponseEvent)
            .where(InterventionResponseEvent.intervention_id == UUID(alert["id"]))
        )
        == 0
    )
    history = await h.client.get(f"{PATH}/{alert['id']}", headers=h.owner.headers)
    history_alert = history.json()
    # The SQLite fixture strips timezone information when it reloads a row.
    history_alert["generated_at"] = (
        datetime.fromisoformat(history_alert["generated_at"])
        .replace(tzinfo=UTC)
        .isoformat()
        .replace("+00:00", "Z")
    )
    assert history_alert == alert


async def test_android_preference_is_additional_to_internal_eligibility(h):
    alert = (await submit(h, seconds=300))["intervention"]
    assert (await eligible(h, alert)).status_code == 200
    assert (await eligible(h, alert, delivery_channel="android")).status_code == 404
    h.pref.notifications_enabled = True
    h.store.commit()
    android = await eligible(h, alert, delivery_channel="android")
    assert android.status_code == 200 and android.json()["delivery"]["channel"] == "android"
    # This is a backend preference, never an assertion about Android permission.
    assert "permission" not in android.json()["delivery"]
    assert (await eligible(h, alert, delivery_channel="push")).status_code == 422


async def test_in_app_response_with_notifications_disabled(h):
    h.pref.notifications_enabled = False
    alert = (await submit(h, seconds=300))["intervention"]
    assert (await eligible(h, alert, delivery_channel="android")).status_code == 404
    available = await h.client.get(
        PATH,
        headers=h.owner.headers,
        params={"deliverable_only": True, "delivery_channel": "in_app"},
    )
    assert available.status_code == 200
    assert [row["id"] for row in available.json()] == [alert["id"]]
    assert (await eligible(h, alert, delivery_channel="in_app")).status_code == 200
    response = await h.client.post(
        f"{PATH}/{alert['id']}/responses",
        headers=h.owner.headers,
        json={"client_response_id": str(uuid4()), "action": "accepted"},
    )
    assert response.status_code == 200, response.text
    assert response.json()["status"] == "accepted"
    assert (await eligible(h, alert, delivery_channel="in_app")).status_code == 404
    history = await h.client.get(f"{PATH}/{alert['id']}", headers=h.owner.headers)
    assert history.json()["status"] == "accepted"
    assert h.pref.notifications_enabled is False


@pytest.mark.parametrize(
    "restriction",
    ["flag", "revoke", "downgrade", "regrant", "config", "style", "pause", "quiet", "stale"],
)
async def test_detail_revalidation_rejects_restricted_history(h, monkeypatch, restriction):
    alert = (await submit(h, seconds=300))["intervention"]
    h.clock.now.return_value += timedelta(seconds=1)
    now = h.clock.now.return_value
    if restriction == "flag":
        monkeypatch.setattr(settings, "general_usage_capture_enabled", False)
    elif restriction in {"revoke", "downgrade", "regrant"}:
        event(
            h,
            now,
            "granted" if restriction == "downgrade" else "revoked",
            settings.usage_metrics_notice_version,
        )
        if restriction == "regrant":
            event(h, now + timedelta(microseconds=1))
    elif restriction == "config":
        h.pref.general_rules_valid_from = now
    elif restriction == "style":
        h.pref.support_style = "disabled"
    elif restriction == "pause":
        h.pref.paused_until = now + timedelta(hours=1)
    elif restriction == "quiet":
        h.pref.quiet_start, h.pref.quiet_end = time(11), time(13)
    else:
        h.clock.now.return_value += timedelta(seconds=900)
    h.store.commit()
    assert (await eligible(h, alert)).status_code == 404
    history = await h.client.get(f"{PATH}/{alert['id']}", headers=h.owner.headers)
    assert history.status_code == 200 and history.json()["delivery"] is None


async def test_replay_can_return_expired_candidate_without_authorizing_delivery(h):
    cid = str(uuid4())
    first = await submit(h, seconds=300, client_metric_id=cid)
    h.clock.now.return_value += timedelta(seconds=901)
    replay = await submit(h, seconds=300, client_metric_id=cid)
    assert replay["replayed"] and replay["intervention"] == first["intervention"]
    assert (await eligible(h, replay["intervention"])).status_code == 404


async def test_postponement_has_new_occurrence_only_when_due_and_does_not_extend_evidence(h):
    alert = (await submit(h, seconds=300))["intervention"]
    keys = [(await eligible(h, alert)).json()["delivery"]["occurrence_key"]]
    for delay in (30, 40):
        due = h.clock.now.return_value + timedelta(seconds=delay)
        body = {
            "client_response_id": str(uuid4()),
            "action": "postponed",
            "postponed_until": due.isoformat(),
        }
        path = f"{PATH}/{alert['id']}/responses"
        reply = await h.client.post(path, headers=h.owner.headers, json=body)
        assert reply.status_code == 200, reply.text
        assert reply.json()["delivery"] is None
        assert (await eligible(h, alert)).status_code == 404
        h.clock.now.return_value = due
        read = await eligible(h, alert)
        assert read.status_code == 200, read.text
        keys.append(read.json()["delivery"]["occurrence_key"])
        assert (await h.client.post(path, headers=h.owner.headers, json=body)).status_code == 200
    assert len(set(keys)) == 3
    h.clock.now.return_value = BASE + timedelta(minutes=20)
    assert (await eligible(h, alert)).status_code == 404
    assert h.store.get(Intervention, UUID(alert["id"])).status == InterventionStatus.POSTPONED


@pytest.mark.parametrize("boundary", ["evidence", "period"])
async def test_snapshot_expires_at_evidence_or_period_boundary(h, boundary):
    if boundary == "period":
        rest(h, end=time(12, 5, 30))
    alert = (await submit(h, seconds=300))["intervention"]
    if boundary == "evidence":
        h.clock.now.return_value += timedelta(seconds=895)
    read = await eligible(h, alert)
    assert read.status_code == 200, read.text
    expiry = datetime.fromisoformat(read.json()["delivery"]["expires_at"])
    assert expiry == h.clock.now.return_value + timedelta(
        seconds=5 if boundary == "evidence" else 30
    )
    h.clock.now.return_value = expiry
    assert (await eligible(h, alert)).status_code == 404


async def test_owner_isolation_and_no_anonymous_delivery(h):
    alert = (await submit(h, seconds=300))["intervention"]
    for headers, expected in ((h.owners[1].headers, 404), ({}, 401)):
        read = await h.client.get(f"{PATH}/{alert['id']}?deliverable_only=true", headers=headers)
        assert read.status_code == expected


@pytest.mark.parametrize("restriction", ["stale", "ended", "revoked_then_granted"])
async def test_historical_focus_needs_recent_active_authorized_context(h, restriction):
    row, metric, focus = h.owner.intervention, h.owner.metric, h.owner.focus
    now = h.clock.now.return_value
    row.status, row.generated_at = InterventionStatus.PENDING, now
    row.responded_at = None
    metric.window_end = now
    metric.window_start = BASE
    metric.context_type, metric.focus_session_id = DetectionContextType.FOCUS_SESSION, focus.id
    focus.started_at, focus.ended_at, focus.outcome = BASE, None, FocusOutcome.ACTIVE
    focus.timing_version = None
    h.store.commit()
    alert = {"id": str(row.id)}
    assert (await eligible(h, alert)).status_code == 200
    if restriction == "stale":
        h.clock.now.return_value += timedelta(seconds=900)
    elif restriction == "ended":
        focus.outcome, focus.ended_at = FocusOutcome.COMPLETED, now
        h.store.commit()
    else:
        event(h, now + timedelta(seconds=1), "revoked")
        event(h, now + timedelta(seconds=2))
        h.clock.now.return_value += timedelta(seconds=3)
    assert (await eligible(h, alert)).status_code == 404
    assert (await h.client.get(f"{PATH}/{row.id}", headers=h.owner.headers)).status_code == 200


async def test_focus_pause_and_resume_do_not_revive_previous_block_notification(h):
    started = await h.client.post(
        "/api/v1/focus-sessions", headers=h.owner.headers, json=focus_payload()
    )
    assert started.status_code == 201, started.text
    session_id = UUID(started.json()["id"])
    row, metric = h.owner.intervention, h.owner.metric
    metric.window_start = h.clock.now.return_value
    h.clock.now.return_value += timedelta(minutes=1)
    metric.window_end = row.generated_at = h.clock.now.return_value
    metric.context_type, metric.focus_session_id = DetectionContextType.FOCUS_SESSION, session_id
    row.status, row.responded_at = InterventionStatus.PENDING, None
    h.store.commit()
    alert = {"id": str(row.id)}
    assert (await eligible(h, alert)).status_code == 200
    for action in ("pause", "resume"):
        h.clock.now.return_value += timedelta(seconds=1)
        changed = await h.client.post(
            f"/api/v1/focus-sessions/{session_id}/events",
            headers=h.owner.headers,
            json={
                "client_event_id": str(uuid4()),
                "action": action,
                "occurred_at": h.clock.now.return_value.isoformat(),
            },
        )
        assert changed.status_code == 201, changed.text
        assert (await eligible(h, alert)).status_code == 404


@pytest.mark.parametrize("flag", [False, True])
async def test_capability_distinguishes_support_operational_flag_consent_and_device(
    h, monkeypatch, flag
):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", flag)
    event(h, h.clock.now.return_value, "granted", settings.usage_metrics_notice_version)
    response = await h.client.get(PREFERENCES, headers=h.owner.headers)
    assert response.status_code == 200
    assert response.json()["general_usage_capture"] == {"supported": True, "enabled": flag}
    assert (await h.client.get(PREFERENCES)).status_code == 401
