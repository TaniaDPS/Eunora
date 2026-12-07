"""BE-8 HTTP contract checks using real SQL against disposable SQLite."""

from datetime import UTC, datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import UUID, uuid4
from zoneinfo import ZoneInfo

import pytest

from app.api.routes import focus as focus_routes
from app.core.config import settings
from app.domain.enums import ConsentAction, ConsentType
from app.ml.dataset import ExcludedSample, build_features, validate_feature_snapshot
from app.models import ConsentEvent, UsageMetric
from app.services import focus, guiding_intentions, metrics
from app.services.detection import get_detection_strategy
from tests.test_focus_contract import focus_payload
from tests.test_guiding_intentions import payload as guiding_payload
from tests.test_ml_dataset import feature_input
from tests.test_owner_isolation import NOW, VERSION
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/usage-metrics"
BASE = NOW - timedelta(minutes=15)


def payload(**changes):
    return {
        "client_metric_id": str(uuid4()),
        "capture_context": "general_usage_v1",
        "observed_category": "social",
        "category_taxonomy_version": VERSION,
        "window_start": BASE.isoformat(),
        "window_end": (BASE + timedelta(minutes=5)).isoformat(),
        "observed_duration_seconds": 120,
        "opening_count": 2,
        "coverage_complete": True,
        **changes,
    }


@pytest.fixture
def h(owners_client, monkeypatch):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    for owner in owners_client.owners:
        owner.consents[1].notice_version = settings.usage_metrics_general_notice_version
    owners_client.store.commit()
    clock = Mock()
    clock.now.return_value = BASE - timedelta(minutes=5)
    for module in (focus, focus_routes, guiding_intentions, metrics):
        monkeypatch.setattr(module, "datetime", clock)
    strategy = Mock(wraps=get_detection_strategy())
    monkeypatch.setattr(get_detection_strategy(), "evaluate", strategy.evaluate)
    return SimpleNamespace(
        **vars(owners_client), owner=owners_client.owners[0], clock=clock, strategy=strategy
    )


async def submit(h, body=None, owner=None):
    return await h.client.post(PATH, headers=(owner or h.owner).headers, json=body or payload())


def consent(h, at, action="granted", version=None, owner=None):
    row = ConsentEvent(
        profile_id=(owner or h.owner).profile_id,
        consent_type=ConsentType.USAGE_METRICS_PROCESSING,
        action=ConsentAction(action),
        notice_version=version or settings.usage_metrics_general_notice_version,
        occurred_at=BASE + timedelta(minutes=at),
    )
    h.store.add(row)
    h.store.commit()
    return row


@pytest.mark.parametrize("coverage", [True, False, None])
async def test_general_storage_is_explicit_and_never_runs_legacy_detection_or_training(h, coverage):
    guiding = await h.client.post(
        "/api/v1/guiding-intentions", headers=h.owner.headers, json=guiding_payload()
    )
    assert guiding.status_code == 201
    response = await submit(h, payload(coverage_complete=coverage))
    assert response.status_code == 201, response.text
    result = response.json()
    row = result["metric"]
    assert row["context_type"] == "general_usage_v1"
    assert row["guiding_intention_id"] == guiding.json()["id"]
    assert row["intention_id"] is row["focus_session_id"] is None
    assert row["declared_category"] is row["planned_duration_seconds"] is None
    assert row["coverage_complete"] is coverage
    assert row["observed_duration_seconds"] == 120
    assert row["opening_count"] == 2
    assert row["strategy_version"] == "rules-general-v1"
    assert row["divergence_detected"] is False
    assert result["intervention"] is None
    stored = h.store.get(UsageMetric, UUID(row["id"]))
    assert stored.feature_snapshot is None
    assert stored.feature_exclusion_reason == "invalid_context"
    h.strategy.evaluate.assert_not_called()


async def test_missing_guiding_intention_is_stored_without_fabricated_context(h):
    result = await submit(h)
    assert result.status_code == 201, result.text
    assert result.json()["metric"]["guiding_intention_id"] is None
    assert result.json()["metric"]["detection_reason"] == "general_usage_missing_guiding_intention"


async def test_repeated_grants_do_not_interrupt_capture_and_training_consent_is_independent(h):
    consent(h, 2)
    h.store.add(
        ConsentEvent(
            profile_id=h.owner.profile_id,
            consent_type=ConsentType.MODEL_TRAINING,
            action=ConsentAction.REVOKED,
            notice_version=settings.model_training_notice_version,
            occurred_at=BASE + timedelta(minutes=3),
        )
    )
    h.store.commit()
    response = await submit(h)
    assert response.status_code == 201, response.text
    assert response.json()["intervention"] is None


async def test_outdated_processing_notice_does_not_authorize_capture(h, monkeypatch):
    monkeypatch.setattr(settings, "usage_metrics_general_notice_version", "consent-next")
    assert (await submit(h)).status_code == 403
    consent(h, 6)
    # Reception is now authorized, but the captured window used the old notice.
    assert (await submit(h)).status_code == 403


async def test_future_capture_within_legacy_clock_skew_is_still_rejected(h):
    now = datetime.now(UTC)
    response = await submit(
        h,
        payload(
            window_start=now.isoformat(),
            window_end=(now + timedelta(seconds=30)).isoformat(),
            observed_duration_seconds=0,
        ),
    )
    assert response.status_code == 422


async def test_general_capture_abstains_even_when_random_forest_is_configured(h, monkeypatch):
    monkeypatch.setattr(settings, "detection_backend", "random_forest")
    response = await submit(h)
    assert response.status_code == 201, response.text
    assert response.json()["metric"]["strategy_name"] == "rules"
    h.strategy.evaluate.assert_not_called()


@pytest.mark.parametrize(
    "change_minute,expected", [(-1, "new"), (0, "new"), (2, None), (5, "old"), (6, "old")]
)
async def test_guiding_intention_requires_whole_window_and_uses_history(h, change_minute, expected):
    first = await h.client.post(
        "/api/v1/guiding-intentions", headers=h.owner.headers, json=guiding_payload()
    )
    h.clock.now.return_value = BASE + timedelta(minutes=change_minute)
    second = await h.client.post(
        "/api/v1/guiding-intentions", headers=h.owner.headers, json=guiding_payload(area="rest")
    )
    assert first.status_code == second.status_code == 201
    result = await submit(h)
    assert result.status_code == 201, result.text
    ids = {"old": first.json()["id"], "new": second.json()["id"], None: None}
    assert result.json()["metric"]["guiding_intention_id"] == ids[expected]


async def test_foreign_intention_and_consent_never_supply_owner_context(h):
    other = h.owners[1]
    await h.client.post("/api/v1/guiding-intentions", headers=other.headers, json=guiding_payload())
    result = await submit(h)
    assert result.json()["metric"]["guiding_intention_id"] is None
    listed = await h.client.get(PATH, headers=other.headers)
    assert result.json()["metric"]["id"] not in [row["id"] for row in listed.json()]
    consent(h, -1, "revoked")
    assert (await submit(h)).status_code == 403
    assert (await submit(h, owner=other)).status_code == 201


@pytest.mark.parametrize("context", ["general_usage_v1", "unknown_v1", "focus_work_v1"])
@pytest.mark.parametrize(
    "phase", ["before_first", "revoked", "gap", "cross_revoke", "old_epoch", "new_epoch"]
)
async def test_capture_and_reception_require_one_authorization_epoch(h, context, phase):
    # Historical grants are replaced only inside the disposable test database.
    grant = h.owner.consents[1]
    grant.occurred_at = BASE - timedelta(minutes=4)
    h.store.commit()
    if phase != "before_first":
        consent(h, -2, "revoked")
    if phase not in {"before_first", "revoked"}:
        consent(h, -1)
    starts = {
        "before_first": -5,
        "revoked": 0,
        "gap": -1.5,
        "cross_revoke": -3,
        "old_epoch": -3,
        "new_epoch": 0,
    }
    ends = {
        "before_first": -4.5,
        "revoked": 1,
        "gap": -0.5,
        "cross_revoke": -0.5,
        "old_epoch": -2.5,
        "new_epoch": 1,
    }
    body = payload(
        capture_context=context,
        window_start=(BASE + timedelta(minutes=starts[phase])).isoformat(),
        window_end=(BASE + timedelta(minutes=ends[phase])).isoformat(),
        observed_duration_seconds=10,
    )
    if context == "focus_work_v1":
        h.clock.now.return_value = BASE
        session = await h.client.post(
            "/api/v1/focus-sessions", headers=h.owner.headers, json=focus_payload()
        )
        body["focus_session_id"] = session.json()["id"]
    response = await submit(h, body)
    assert response.status_code == (201 if phase == "new_epoch" else 403), response.text


async def test_identical_replay_changed_content_and_regrant_cannot_reauthorize_old_capture(h):
    body = payload()
    first = await submit(h, body)
    assert first.status_code == 201
    replay = await submit(h, body)
    assert replay.status_code == 200
    assert replay.json()["metric"] == first.json()["metric"]
    assert (await submit(h, {**body, "opening_count": 3})).status_code == 409
    offset = timezone(timedelta(hours=-3))
    same = {
        **body,
        **{
            key: datetime.fromisoformat(body[key]).astimezone(offset).isoformat()
            for key in ("window_start", "window_end")
        },
    }
    assert (await submit(h, same)).status_code == 200
    consent(h, 6, "revoked")
    assert (await submit(h, body)).status_code == 403
    consent(h, 7)
    assert (await submit(h, body)).status_code == 403


@pytest.mark.parametrize("change", [{"capture_context": None}, {"capture_context": "unknown_v1"}])
async def test_absent_session_does_not_mean_general_usage(h, change):
    response = await submit(h, payload(**change))
    assert response.status_code == 201, response.text
    assert response.json()["metric"]["context_type"] == "none"
    assert response.json()["intervention"] is None


@pytest.mark.parametrize(
    "changes",
    [
        {"focus_session_id": str(uuid4())},
        {"intention_id": str(uuid4())},
        {"capture_context": "unknown_v1", "focus_session_id": str(uuid4())},
        {"capture_context": "focus_work_v1"},
        {"capture_context": "general_usage_v2"},
        {"observed_duration_seconds": 301},
        {"window_end": BASE.isoformat()},
        {"window_start": (BASE + timedelta(minutes=6)).isoformat()},
        {"window_start": (BASE - timedelta(days=2)).isoformat()},
        {"window_start": BASE.replace(tzinfo=None).isoformat()},
        {"guiding_intention_id": str(uuid4())},
        {"package_name": "private.app"},
    ],
)
async def test_invalid_intervals_and_incompatible_evidence_are_rejected(h, changes):
    assert (await submit(h, payload(**changes))).status_code == 422


async def test_category_partition_budget_duplicate_partial_overlap_and_coverage(h):
    assert (await submit(h)).status_code == 201
    assert (await submit(h)).status_code == 409
    assert (
        await submit(h, payload(observed_category="video", observed_duration_seconds=180))
    ).status_code == 201
    assert (
        await submit(h, payload(observed_category="work", observed_duration_seconds=1))
    ).status_code == 409
    assert (
        await submit(
            h,
            payload(observed_category="work", observed_duration_seconds=0, coverage_complete=False),
        )
    ).status_code == 409
    assert (
        await submit(
            h,
            payload(
                observed_category="work", window_start=(BASE + timedelta(minutes=1)).isoformat()
            ),
        )
    ).status_code == 409


@pytest.mark.parametrize("general_first", [True, False])
async def test_general_and_legacy_contexts_cannot_overlap_even_across_categories(h, general_first):
    general = payload()
    legacy = payload(capture_context=None, observed_category="video")
    first, second = (general, legacy) if general_first else (legacy, general)
    assert (await submit(h, first)).status_code == 201
    assert (await submit(h, second)).status_code == 409


async def test_focus_work_rest_and_delayed_resume_preserve_general_boundaries(h):
    h.clock.now.return_value = BASE
    session = await h.client.post(
        "/api/v1/focus-sessions", headers=h.owner.headers, json=focus_payload()
    )
    sid = session.json()["id"]
    assert (await submit(h)).status_code == 409  # Work exists even without focus metrics.
    h.clock.now.return_value = BASE + timedelta(minutes=5)
    pause = await h.client.post(
        f"/api/v1/focus-sessions/{sid}/events",
        headers=h.owner.headers,
        json={"client_event_id": str(uuid4()), "action": "pause"},
    )
    assert pause.status_code == 201
    work = payload(capture_context="focus_work_v1", focus_session_id=sid)
    assert (await submit(h, work)).status_code == 201
    rest = payload(
        window_start=(BASE + timedelta(minutes=5)).isoformat(),
        window_end=(BASE + timedelta(minutes=10)).isoformat(),
    )
    assert (await submit(h, rest)).status_code == 201
    h.clock.now.return_value = BASE + timedelta(minutes=12)
    delayed = await h.client.post(
        f"/api/v1/focus-sessions/{sid}/events",
        headers=h.owner.headers,
        json={
            "client_event_id": str(uuid4()),
            "action": "resume",
            "occurred_at": (BASE + timedelta(minutes=7)).isoformat(),
        },
    )
    assert delayed.status_code == 409
    resume = await h.client.post(
        f"/api/v1/focus-sessions/{sid}/events",
        headers=h.owner.headers,
        json={
            "client_event_id": str(uuid4()),
            "action": "resume",
            "occurred_at": (BASE + timedelta(minutes=10)).isoformat(),
        },
    )
    assert resume.status_code == 201, resume.text


def test_general_context_cannot_expand_be6_snapshot_contract():
    features = build_features(feature_input())
    snapshot = features.to_dict()
    snapshot["context_type"] = "general_usage_v1"
    assert isinstance(validate_feature_snapshot(snapshot), ExcludedSample)


async def test_ana02_controlled_general_usage_reaches_analytics(h):
    """Synthetic aggregates exercise HTTP, persistence, report and owner isolation.

    This does not validate Android's physical capture; the fixture uses SQLite
    in memory and no real profile or training data is modified.
    """
    zone = ZoneInfo("America/Santiago")
    params = {
        "time_zone": zone.key,
        "start_date": (NOW - timedelta(hours=1)).astimezone(zone).date().isoformat(),
        "end_date": NOW.astimezone(zone).date().isoformat(),
    }
    report_path = "/api/v1/analytics/report"
    before = await h.client.get(report_path, headers=h.owner.headers, params=params)
    assert before.status_code == 200, before.text
    other = h.owners[1]
    other_before = await h.client.get(report_path, headers=other.headers, params=params)
    assert other_before.status_code == 200, other_before.text
    for category, seconds in [("social", 120), ("video", 60), ("study", 90)]:
        response = await submit(
            h, payload(observed_category=category, observed_duration_seconds=seconds)
        )
        assert response.status_code == 201, response.text
        assert response.json()["metric"]["observed_duration_seconds"] == seconds
    after = await h.client.get(report_path, headers=h.owner.headers, params=params)
    assert after.status_code == 200, after.text
    baseline = before.json()["period"]
    result = after.json()["period"]
    assert result["usage_seconds"] == (baseline["usage_seconds"] or 0) + 270
    for category, seconds in [("social", 120), ("video", 60), ("study", 90)]:
        assert result["usage_by_category"][category] == (
            baseline["usage_by_category"].get(category, 0) + seconds
        )
    other_after = await h.client.get(report_path, headers=other.headers, params=params)
    assert other_after.status_code == 200, other_after.text
    assert (
        other_after.json()["period"]["usage_seconds"]
        == (other_before.json()["period"]["usage_seconds"])
    )
