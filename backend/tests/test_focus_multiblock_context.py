from datetime import timedelta
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import delete, select

from app.domain.enums import IntentionStatus
from app.models import FocusEvent, FocusSession, Intention, InterventionPreference, UsageMetric
from app.services.detection import get_detection_strategy
from tests.test_focus_contract import (
    BASE,
    VERSION,
    finish,
    focus_payload,
    send_event,
    start,
)
from tests.test_focus_contract import h as h
from tests.test_owner_isolation import owners_client as owners_client

METRICS = "/api/v1/usage-metrics"


def metric_payload(session, begin, end, **changes):
    return {
        "client_metric_id": str(uuid4()),
        "focus_session_id": session["id"],
        "observed_category": "social",
        "category_taxonomy_version": VERSION,
        "window_start": (BASE + timedelta(minutes=begin)).isoformat(),
        "window_end": (BASE + timedelta(minutes=end)).isoformat(),
        "observed_duration_seconds": 60 * (end - begin),
        "opening_count": 4,
        **changes,
    }


async def three_blocks(h, **changes):
    session = await start(h, focus_payload(planned_duration_seconds=1500, **changes))
    for action, minute in [
        ("start_rest", 25),
        ("end_rest", 30),
        ("start_rest", 55),
        ("end_rest", 60),
    ]:
        response = await send_event(h, session, action, minute)
        assert response.status_code == 201, response.text
    preference = h.store.get(InterventionPreference, h.owner.profile_id)
    preference.max_per_24_hours = 20
    h.store.commit()
    return session


@pytest.mark.parametrize(
    "begin,end", [(0, 25), (30, 55), (60, 85)], ids=["first", "second", "third"]
)
@pytest.mark.parametrize("state", ["active", "completed", "abandoned", "old", "partial_coverage"])
async def test_work_blocks_reach_detection_with_original_plan(h, monkeypatch, begin, end, state):
    session = await three_blocks(h)
    if state in {"completed", "abandoned", "old"}:
        response, _ = await finish(
            h, session, 85, outcome="abandoned" if state == "abandoned" else "completed"
        )
        assert response.status_code == 200, response.text
        assert response.json()["effective_duration_seconds"] == 4500
        assert response.json()["planned_duration_seconds"] == 1500
    h.clock.now.return_value = BASE + timedelta(minutes=120 if state == "old" else 85)
    strategy = get_detection_strategy()
    evaluate = Mock(wraps=strategy.evaluate)
    monkeypatch.setattr(strategy, "evaluate", evaluate)
    response = await h.client.post(
        METRICS,
        headers=h.owner.headers,
        json=metric_payload(session, begin, end, coverage_complete=state != "partial_coverage"),
    )
    assert response.status_code == 201, response.text
    data = response.json()
    valid = state not in {"abandoned", "partial_coverage"}
    recent_active = state in {"active", "partial_coverage"} and end == 85
    if recent_active:
        evaluate.assert_not_called()
        assert data["metric"]["strategy_version"] == "rules-session-v1"
    else:
        evaluate.assert_called_once()
        evaluated = evaluate.call_args.args[0]
        assert evaluated.context_is_valid is valid
        assert evaluated.planned_duration_seconds == 1500
    assert data["metric"]["planned_duration_seconds"] == 1500
    assert data["metric"]["divergence_detected"] is valid
    assert data["metric"]["detection_reason"] == (
        "category_divergence" if valid else "insufficient_context"
    )
    assert (data["intervention"] is not None) is (valid and recent_active)
    stored = h.store.get(UsageMetric, UUID(data["metric"]["id"]))
    assert (stored.feature_snapshot is not None) is valid
    if valid:
        assert stored.feature_snapshot["planned_duration_seconds"] == 1500
    else:
        assert stored.feature_exclusion_reason == "invalid_context"


@pytest.mark.parametrize(
    "begin,end",
    [(-5, 0), (25, 30), (24, 26), (54, 61), (65, 70), (64, 71), (84, 86), (85, 90)],
    ids=[
        "before_start",
        "rest",
        "work_rest",
        "two_blocks",
        "pause",
        "cross_pause",
        "cross_end",
        "after_end",
    ],
)
async def test_incompatible_windows_are_stored_without_detection(h, begin, end):
    session = await three_blocks(h)
    assert (await send_event(h, session, "pause", 65)).status_code == 201
    assert (await send_event(h, session, "resume", 70)).status_code == 201
    response, _ = await finish(h, session, 85)
    assert response.status_code == 200
    h.clock.now.return_value = BASE + timedelta(minutes=90)
    response = await h.client.post(
        METRICS, headers=h.owner.headers, json=metric_payload(session, begin, end)
    )
    assert response.status_code == 201, response.text
    data = response.json()
    assert data["metric"]["detection_reason"] == "insufficient_context"
    assert data["intervention"] is None
    stored = h.store.get(UsageMetric, UUID(data["metric"]["id"]))
    assert stored.feature_snapshot is None
    assert stored.feature_exclusion_reason == "invalid_context"


async def test_later_block_replay_overlap_and_foreign_owner(h):
    session = await three_blocks(h)
    h.clock.now.return_value = BASE + timedelta(minutes=85)
    payload = metric_payload(session, 60, 85, coverage_complete=True)
    created = await h.client.post(METRICS, headers=h.owner.headers, json=payload)
    assert created.status_code == 201, created.text
    assert created.json()["intervention"] is not None
    replay = await h.client.post(METRICS, headers=h.owner.headers, json=payload)
    assert replay.status_code == 200
    assert replay.json()["replayed"] is True
    assert replay.json()["metric"] == created.json()["metric"]
    assert replay.json()["intervention"] == created.json()["intervention"]
    changed = await h.client.post(
        METRICS, headers=h.owner.headers, json={**payload, "opening_count": 5}
    )
    assert changed.status_code == 409
    overlap = await h.client.post(
        METRICS, headers=h.owner.headers, json=metric_payload(session, 70, 80)
    )
    assert overlap.status_code == 409
    assert "overlaps existing data" in overlap.text
    foreign = await h.client.post(METRICS, headers=h.owners[1].headers, json=payload)
    missing = await h.client.post(
        METRICS,
        headers=h.owners[1].headers,
        json={**payload, "focus_session_id": str(uuid4())},
    )
    assert foreign.status_code == missing.status_code == 404
    assert foreign.json() == missing.json()
    stored = list(
        h.store.scalars(
            select(UsageMetric).where(UsageMetric.focus_session_id == UUID(session["id"]))
        )
    )
    assert len(stored) == 1


@pytest.mark.parametrize("state", ["no_events", "legacy_partial", "taxonomy"])
async def test_work_context_requires_complete_events_and_matching_taxonomy(h, state):
    session = await three_blocks(h)
    model = h.store.get(FocusSession, UUID(session["id"]))
    if state == "no_events":
        h.store.execute(delete(FocusEvent).where(FocusEvent.focus_session_id == model.id))
    elif state == "legacy_partial":
        model.timing_version = "legacy-partial"
    else:
        model.category_taxonomy_version = "unsupported-v99"
    h.store.commit()
    h.clock.now.return_value = BASE + timedelta(minutes=85)
    response = await h.client.post(
        METRICS,
        headers=h.owner.headers,
        json=metric_payload(session, 60, 85, coverage_complete=True),
    )
    assert response.status_code == 201, response.text
    assert response.json()["metric"]["detection_reason"] == "insufficient_context"
    assert response.json()["intervention"] is None


@pytest.mark.parametrize(
    "state", ["valid", "cancelled", "category", "taxonomy", "starts_late", "ends_early", "foreign"]
)
async def test_later_block_still_validates_linked_intention(h, state):
    intention = Intention(
        profile_id=h.owner.profile_id,
        category="study",
        category_taxonomy_version=VERSION,
        starts_at=BASE - timedelta(minutes=1),
        ends_at=BASE + timedelta(minutes=90),
    )
    h.store.add(intention)
    h.store.commit()
    session = await three_blocks(h, intention_id=str(intention.id))
    if state == "cancelled":
        intention.status = IntentionStatus.CANCELLED
    elif state == "category":
        intention.category = "social"
    elif state == "taxonomy":
        intention.category_taxonomy_version = "unsupported-v99"
    elif state == "starts_late":
        intention.starts_at = BASE + timedelta(minutes=61)
    elif state == "ends_early":
        intention.ends_at = BASE + timedelta(minutes=84)
    elif state == "foreign":
        model = h.store.get(FocusSession, UUID(session["id"]))
        model.intention_id = h.owners[1].intention_id
    h.store.commit()
    h.clock.now.return_value = BASE + timedelta(minutes=85)
    response = await h.client.post(
        METRICS,
        headers=h.owner.headers,
        json=metric_payload(session, 60, 85, coverage_complete=True),
    )
    assert response.status_code == 201, response.text
    valid = state == "valid"
    assert response.json()["metric"]["divergence_detected"] is valid
    assert (response.json()["intervention"] is not None) is valid
    assert response.json()["metric"]["detection_reason"] == (
        "category_divergence" if valid else "insufficient_context"
    )
