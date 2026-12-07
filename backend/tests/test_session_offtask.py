from datetime import time, timedelta, timezone
from uuid import UUID, uuid4

import pytest
from sqlalchemy import select

from app.core.config import settings
from app.domain.enums import ConsentType
from app.models import InterventionPreference, UsageMetric
from app.services import consents
from tests.test_focus_contract import BASE, finish, focus_payload, send_event, start
from tests.test_focus_contract import h as h
from tests.test_focus_multiblock_context import METRICS, metric_payload
from tests.test_owner_isolation import owners_client as owners_client


@pytest.fixture
def preference(h):
    preference = h.store.get(InterventionPreference, h.owner.profile_id)
    preference.max_per_24_hours = 20
    h.store.commit()
    return preference


async def submit(h, session, begin, end, category, seconds, **changes):
    payload = metric_payload(
        session,
        begin,
        end,
        observed_category=category,
        observed_duration_seconds=seconds,
        opening_count=0,
        coverage_complete=True,
    )
    payload.update(changes)
    response = await h.client.post(METRICS, headers=h.owner.headers, json=payload)
    assert response.status_code == 201, response.text
    return response.json()


async def test_120_90_90_reaches_threshold_in_one_window(h, preference):
    session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=15)
    for category, seconds in [("social", 120), ("video", 90)]:
        data = await submit(h, session, 10, 15, category, seconds)
        assert data["intervention"] is None
    data = await submit(h, session, 10, 15, "communication", 90)
    assert data["intervention"] is not None, data["metric"]
    assert data["metric"]["observed_duration_seconds"] == 90
    assert data["metric"]["strategy_version"] == "rules-session-v1"
    stored = h.store.get(UsageMetric, UUID(data["metric"]["id"]))
    assert stored.feature_snapshot["observed_duration_seconds"] == 90
    assert stored.feature_snapshot["window_duration_seconds"] == 300
    assert stored.feature_snapshot["planned_duration_seconds"] == 1800


async def test_custom_limit_above_product_ceiling_cannot_generate_fifth(h, preference):
    session = await start(h, focus_payload(planned_duration_seconds=3600))
    # The owner fixture already has one intervention in the shared rolling window.
    for index in range(4):
        begin, end = index * 5, (index + 1) * 5
        h.clock.now.return_value = BASE + timedelta(minutes=end)
        data = await submit(h, session, begin, end, "social", 300)
        assert data["metric"]["divergence_detected"] is True
        assert (data["intervention"] is not None) is (index < 3)
    h.store.refresh(preference)
    assert preference.max_per_24_hours == 20  # The cap does not overwrite custom storage.


@pytest.mark.parametrize("seconds", [299, 300, 301])
async def test_single_category_threshold_without_openings_or_minimum_share(h, preference, seconds):
    session = await start(h, focus_payload(planned_duration_seconds=3600))
    h.clock.now.return_value = BASE + timedelta(minutes=30)
    data = await submit(h, session, 0, 30, "video", seconds)
    assert (data["intervention"] is not None) is (seconds >= 300)


async def test_threshold_remains_configurable(h, preference, monkeypatch):
    monkeypatch.setattr(settings, "detection_min_off_task_seconds", 150)
    session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=5)
    data = await submit(h, session, 0, 5, "social", 149)
    assert data["intervention"] is None
    data = await submit(h, session, 0, 5, "video", 1)
    assert data["intervention"] is not None


@pytest.mark.parametrize(
    "declared,observed,coverage,reason",
    [
        ("study", "study", True, "aligned_category"),
        ("study", "unknown", True, "session_evidence_ineligible"),
        ("study", "other", True, "session_evidence_ineligible"),
        ("study", "social", False, "insufficient_context"),
        ("study", "social", None, "session_evidence_ineligible"),
        ("wellbeing", "video", True, "session_evidence_ineligible"),
    ],
)
async def test_ineligible_usage_cannot_trigger_or_supply_evidence(
    h, preference, declared, observed, coverage, reason
):
    session = await start(h, focus_payload(category=declared))
    h.clock.now.return_value = BASE + timedelta(minutes=5)
    data = await submit(h, session, 0, 5, observed, 300, coverage_complete=coverage)
    assert data["intervention"] is None
    assert data["metric"]["detection_reason"] == reason
    h.clock.now.return_value = BASE + timedelta(minutes=10)
    data = await submit(h, session, 5, 10, "communication", 299)
    assert data["intervention"] is None


async def test_blocks_aligned_usage_pause_and_rest_preserve_only_work_evidence(h, preference):
    session = await start(h, focus_payload(planned_duration_seconds=600))
    h.clock.now.return_value = BASE + timedelta(minutes=5)
    assert (await submit(h, session, 0, 5, "social", 120))["intervention"] is None
    assert (await send_event(h, session, "start_rest", 10)).status_code == 201
    # A work window delivered during rest has no immediate intervention.
    rest_delivery = await submit(h, session, 5, 10, "video", 90)
    assert rest_delivery["metric"]["detection_reason"] == "session_evidence_ineligible"
    h.clock.now.return_value = BASE + timedelta(minutes=15)
    rest_metric = await submit(h, session, 10, 15, "communication", 300)
    assert rest_metric["metric"]["detection_reason"] == "insufficient_context"
    assert (await send_event(h, session, "end_rest", 15)).status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=20)
    aligned = await submit(h, session, 15, 20, "study", 300)
    assert aligned["intervention"] is None
    assert (await send_event(h, session, "pause", 20)).status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=25)
    paused = await submit(h, session, 20, 25, "entertainment", 300)
    assert paused["metric"]["detection_reason"] == "insufficient_context"
    assert (await send_event(h, session, "resume", 25)).status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=30)
    assert (await submit(h, session, 25, 30, "social", 90))["intervention"] is not None


@pytest.mark.parametrize(
    "first_kind,next_window",
    [
        ("study", (0, 5)),  # Aligned seconds still occupy time in the partition.
        ("unknown", (0, 5)),  # Unknown seconds still occupy time in the partition.
        ("social", (0, 5)),
        ("social", (2, 7)),
        ("social", (1, 4)),  # Nested intervals are ambiguous too.
    ],
)
async def test_inconsistent_or_overlapping_windows_are_rejected(
    h, preference, first_kind, next_window
):
    session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=7)
    assert (await submit(h, session, 0, 5, first_kind, 160))["intervention"] is None
    conflicting = metric_payload(
        session, *next_window, observed_category="video", observed_duration_seconds=160
    )
    assert (
        await h.client.post(METRICS, headers=h.owner.headers, json=conflicting)
    ).status_code == 409
    h.clock.now.return_value = BASE + timedelta(minutes=12)
    remaining = 140 if first_kind == "social" else 300
    assert (await submit(h, session, 7, 12, "entertainment", remaining - 1))["intervention"] is None
    assert (await submit(h, session, 7, 12, "communication", 1))["intervention"] is not None


@pytest.mark.parametrize("coverage", [False, None])
async def test_fractional_focus_window_counts_incomplete_usage(h, preference, coverage):
    session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=5)
    end = BASE + timedelta(seconds=299, milliseconds=999)
    first = metric_payload(
        session,
        0,
        5,
        window_end=end.isoformat(),
        observed_category="unknown",
        observed_duration_seconds=150,
        coverage_complete=coverage,
    )
    second = {
        **first,
        "window_start": BASE.astimezone(timezone(timedelta(hours=-3))).isoformat(),
        "client_metric_id": str(uuid4()),
        "observed_category": "social",
        "observed_duration_seconds": 149,
        "coverage_complete": True,
    }
    duplicate = {**first, "client_metric_id": str(uuid4()), "observed_duration_seconds": 1}
    for body, expected in [
        (first, 201),
        (duplicate, 409),
        ({**second, "observed_duration_seconds": 150}, 409),
        (second, 201),
    ]:
        response = await h.client.post(METRICS, headers=h.owner.headers, json=body)
        assert response.status_code == expected, response.text
    stored = h.store.scalars(
        select(UsageMetric).where(UsageMetric.focus_session_id == UUID(session["id"]))
    ).all()
    assert {metric.observed_duration_seconds for metric in stored} == {149, 150}


@pytest.mark.parametrize("historical_category,historical_seconds", [("unknown", 2), ("social", 1)])
async def test_invalid_historical_partition_cannot_supply_off_task_time(
    h, preference, historical_category, historical_seconds
):
    session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=5)
    initial = await submit(h, session, 0, 5, "social", 299)
    first = h.store.get(UsageMetric, UUID(initial["metric"]["id"]))
    historical = {
        column.key: getattr(first, column.key) for column in UsageMetric.__table__.columns
    }
    historical.update(
        id=uuid4(),
        client_metric_id=uuid4(),
        observed_category=historical_category,
        observed_duration_seconds=historical_seconds,
        coverage_complete=False,
    )
    h.store.add(UsageMetric(**historical))
    h.store.commit()

    h.clock.now.return_value = BASE + timedelta(minutes=10)
    assert (await submit(h, session, 5, 10, "video", 1))["intervention"] is None
    assert (await submit(h, session, 5, 10, "entertainment", 299))["intervention"] is not None


async def test_out_of_order_and_old_evidence_waits_for_newer_recent_usage(h, preference):
    session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=30)
    assert (await submit(h, session, 20, 25, "video", 100))["intervention"] is None
    assert (await submit(h, session, 0, 5, "entertainment", 100))["intervention"] is None
    assert (await submit(h, session, 18, 20, "social", 100))["intervention"] is None
    assert (await submit(h, session, 25, 30, "communication", 1))["intervention"] is not None


async def test_consumed_window_and_crossing_cutoff_cannot_trigger_again(h, preference):
    session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=10)
    assert (await submit(h, session, 0, 5, "social", 300))["intervention"] is not None
    for begin, end, category, seconds in [(0, 5, "video", 120), (4, 10, "entertainment", 300)]:
        body = metric_payload(
            session, begin, end, observed_category=category, observed_duration_seconds=seconds
        )
        assert (await h.client.post(METRICS, headers=h.owner.headers, json=body)).status_code == 409
    assert (await submit(h, session, 5, 10, "social", 299))["intervention"] is None
    assert (await submit(h, session, 5, 10, "video", 1))["intervention"] is not None


async def test_new_session_does_not_inherit_evidence(h, preference):
    session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=5)
    assert (await submit(h, session, 0, 5, "social", 299))["intervention"] is None
    response, _ = await finish(h, session, 5)
    assert response.status_code == 200
    next_session = await start(h)
    h.clock.now.return_value = BASE + timedelta(minutes=10)
    assert (await submit(h, next_session, 5, 10, "video", 1))["intervention"] is None


@pytest.mark.parametrize("restriction", ["quiet", "paused", "disabled", "quota"])
async def test_preferences_suppress_without_consuming_evidence(h, preference, restriction):
    session = await start(h)
    if restriction == "quiet":
        preference.quiet_start, preference.quiet_end = time.min, time.max
    elif restriction == "paused":
        preference.paused_until = BASE + timedelta(minutes=30)
    elif restriction == "disabled":
        preference.intention_deviation_enabled = False
    else:
        preference.max_per_24_hours = 1  # The fixture already has one intervention.
    h.store.commit()
    h.clock.now.return_value = BASE + timedelta(minutes=10)
    data = await submit(h, session, 0, 5, "social", 300)
    assert data["metric"]["divergence_detected"] is True
    assert data["intervention"] is None
    preference.quiet_start = preference.quiet_end = preference.paused_until = None
    preference.max_per_24_hours = 20
    preference.intention_deviation_enabled = True
    h.store.commit()
    data = await submit(h, session, 5, 10, "social", 1)
    assert data["intervention"] is not None


@pytest.mark.parametrize("expanded_scope", [False, True])
async def test_regrant_excludes_pre_revocation_and_gap_windows(
    h, preference, monkeypatch, expanded_scope
):
    session = await start(h)
    for event in h.owner.consents:
        event.occurred_at = BASE - timedelta(minutes=1)
    h.store.commit()
    monkeypatch.setattr(consents, "datetime", h.clock)

    async def change_consent(action, minute):
        h.clock.now.return_value = BASE + timedelta(minutes=minute)
        response = await h.client.post(
            "/api/v1/privacy/consent-events",
            headers=h.owner.headers,
            json={
                "consent_type": ConsentType.USAGE_METRICS_PROCESSING,
                "notice_version": settings.usage_metrics_general_notice_version
                if expanded_scope
                else settings.usage_metrics_notice_version,
                **(
                    {"presented_notice_version": settings.usage_metrics_general_notice_version}
                    if expanded_scope and action == "granted"
                    else {}
                ),
                "action": action,
            },
        )
        assert response.status_code == 201, response.text

    h.clock.now.return_value = BASE + timedelta(minutes=5)
    assert (await submit(h, session, 0, 5, "social", 299))["intervention"] is None
    await change_consent("revoked", 5)
    rejected = await h.client.post(
        METRICS, headers=h.owner.headers, json=metric_payload(session, 0, 5)
    )
    assert rejected.status_code == 403
    await change_consent("granted", 10)
    h.clock.now.return_value = BASE + timedelta(minutes=15)
    assert (await submit(h, session, 5, 10, "video", 300))["intervention"] is None
    assert (await submit(h, session, 10, 15, "communication", 299))["intervention"] is None
    assert (await submit(h, session, 10, 15, "social", 1))["intervention"] is not None
