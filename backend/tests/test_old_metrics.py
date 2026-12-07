import asyncio
import hashlib
import json
import threading
from collections.abc import AsyncIterator
from datetime import UTC, datetime, time, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock
from uuid import uuid4

import httpx
import pytest
from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from pydantic import ValidationError
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.dependencies import get_current_profile, get_current_session
from app.api.routes.usage import router
from app.core.config import Settings, settings
from app.core.errors import AppError, app_error_handler, validation_error_handler
from app.core.telemetry import install_telemetry
from app.db.session import get_db
from app.domain.enums import (
    ConsentAction,
    ConsentType,
    FocusOutcome,
    IntentionStatus,
    InterventionStatus,
)
from app.models import (
    AnonymousProfile,
    AnonymousSession,
    ConsentEvent,
    FocusSession,
    Intention,
    Intervention,
    InterventionPreference,
    UsageMetric,
)
from app.schemas.mvp import UsageMetricCreate
from app.services import metrics
from app.services.detection import get_detection_strategy

NOW = datetime.now(UTC)
VERSION = "categories-provisional-v1"


def test_coverage_metadata_preserves_legacy_fingerprint() -> None:
    payload = UsageMetricCreate.model_validate(metric_payload(NOW))
    legacy = payload.model_dump(
        mode="json", exclude={"client_metric_id", "coverage_complete", "capture_context"}
    )
    expected = hashlib.sha256(
        json.dumps(legacy, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()
    assert metrics.metric_payload_fingerprint(payload) == expected
    assert (
        metrics.metric_payload_fingerprint(payload.model_copy(update={"coverage_complete": None}))
        == expected
    )
    assert (
        metrics.metric_payload_fingerprint(payload.model_copy(update={"coverage_complete": False}))
        != expected
    )


@pytest.mark.parametrize("coverage", [None, True, False])
async def test_partial_coverage_is_stored_but_abstains_and_excludes_training(
    metric_client, coverage
):
    h = metric_client
    payload = metric_payload(NOW, intention_id=str(h.intention.id), coverage_complete=coverage)
    response = await h.client.post("/api/v1/usage-metrics", json=payload)
    assert response.status_code == 201
    body = response.json()
    assert body["metric"]["coverage_complete"] is coverage
    assert (body["intervention"] is None) == (coverage is False)
    assert h.strategy.evaluate.call_args.args[0].context_is_valid is (coverage is not False)
    metric = h.db.add.call_args_list[0].args[0]
    assert metric.intention_id == h.intention.id
    if coverage is False:
        assert body["metric"]["detection_reason"] == "insufficient_context"
        assert metric.feature_snapshot is None
        assert metric.feature_exclusion_reason == "invalid_context"
    h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, metric, None]
    replay = await h.client.post("/api/v1/usage-metrics", json=payload)
    assert replay.status_code == 200
    assert replay.json()["replayed"] is True
    h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, metric, None]
    changed = await h.client.post(
        "/api/v1/usage-metrics", json={**payload, "coverage_complete": not coverage}
    )
    assert changed.status_code == 409


def metric_payload(end: datetime, **changes) -> dict[str, object]:
    return {
        "client_metric_id": str(uuid4()),
        "observed_category": "social",
        "category_taxonomy_version": VERSION,
        "window_start": (end - timedelta(minutes=10)).isoformat(),
        "window_end": end.isoformat(),
        "observed_duration_seconds": 600,
        "opening_count": 4,
        **changes,
    }


async def test_detection_telemetry_counts_new_decisions_without_private_labels(metric_client):
    from prometheus_client import generate_latest

    h = metric_client
    telemetry = install_telemetry(h.app)
    payload = metric_payload(NOW, intention_id=str(h.intention.id))
    response = await h.client.post("/api/v1/usage-metrics", json=payload)
    assert response.status_code == 201
    metric = h.db.add.call_args_list[0].args[0]
    h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, metric, None]
    assert (await h.client.post("/api/v1/usage-metrics", json=payload)).status_code == 200
    assert (
        telemetry.registry.get_sample_value(
            "detection_results_total", {"strategy": "rules", "outcome": "intervene"}
        )
        == 1
    )
    assert (
        telemetry.registry.get_sample_value(
            "usage_metric_processing_seconds_count", {"strategy": "rules"}
        )
        == 2
    )
    exported = generate_latest(telemetry.registry).decode()
    assert str(h.profile.id) not in exported
    assert str(payload["client_metric_id"]) not in exported


async def test_slow_detection_does_not_block_other_requests(metric_client):
    h = metric_client
    entered, release = threading.Event(), threading.Event()
    evaluate = h.strategy.evaluate

    def slow_evaluate(value):
        entered.set()
        release.wait(3)
        return evaluate(value)

    h.strategy.evaluate = Mock(side_effect=slow_evaluate)

    @h.app.get("/responsive")
    async def responsive():
        return {"ok": True}

    request = asyncio.create_task(
        h.client.post(
            "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
        )
    )
    try:
        assert await asyncio.to_thread(entered.wait, 2)
        assert not request.done()
        reply = await asyncio.wait_for(h.client.get("/responsive"), timeout=1)
        assert reply.status_code == 200
    finally:
        release.set()
    assert (await request).status_code == 201


def metric_payload_at_offset(payload: dict[str, object], offset_hours: int) -> dict[str, object]:
    converted = dict(payload)
    target_timezone = timezone(timedelta(hours=offset_hours))

    for field in ("window_start", "window_end"):
        converted[field] = (
            datetime.fromisoformat(str(payload[field])).astimezone(target_timezone).isoformat()
        )

    return converted


@pytest.fixture
async def metric_client(monkeypatch) -> AsyncIterator[SimpleNamespace]:
    monkeypatch.setattr(settings, "metric_intervention_max_age_seconds", 900)
    clock = Mock()
    clock.now.return_value = NOW
    monkeypatch.setattr(metrics, "datetime", clock)
    profile = AnonymousProfile(id=uuid4())
    session = AnonymousSession(id=uuid4(), profile_id=profile.id)
    intention = Intention(
        id=uuid4(),
        profile_id=profile.id,
        category="study",
        category_taxonomy_version=VERSION,
        starts_at=NOW - timedelta(hours=2),
        ends_at=NOW + timedelta(hours=1),
        status=IntentionStatus.PLANNED,
    )
    consent = ConsentEvent(
        profile_id=profile.id,
        consent_type=ConsentType.USAGE_METRICS_PROCESSING,
        action=ConsentAction.GRANTED,
        notice_version=settings.usage_metrics_notice_version,
    )
    db = AsyncMock(spec=AsyncSession)
    db.scalar.side_effect = [profile.id, session.id, consent, None, intention, None, None, 0]
    db.execute.return_value = Mock(tuples=Mock(return_value=[]))
    db.get.return_value = InterventionPreference(time_zone="UTC", max_per_24_hours=4)

    def assign_database_defaults(entity) -> None:
        entity.id = uuid4()
        if isinstance(entity, UsageMetric):
            entity.created_at = NOW
        elif isinstance(entity, Intervention):
            entity.generated_at = NOW
            entity.status = InterventionStatus.PENDING

    db.add.side_effect = assign_database_defaults
    strategy = Mock(wraps=get_detection_strategy())
    test_app = FastAPI()
    test_app.include_router(router, prefix="/api/v1")
    test_app.add_exception_handler(AppError, app_error_handler)
    test_app.add_exception_handler(RequestValidationError, validation_error_handler)
    test_app.dependency_overrides[get_db] = lambda: db
    test_app.dependency_overrides[get_current_profile] = lambda: profile
    test_app.dependency_overrides[get_current_session] = lambda: session
    test_app.dependency_overrides[get_detection_strategy] = lambda: strategy
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=test_app), base_url="http://test"
    ) as client:
        yield SimpleNamespace(
            client=client,
            app=test_app,
            db=db,
            strategy=strategy,
            clock=clock,
            profile=profile,
            session=session,
            intention=intention,
            consent=consent,
        )


@pytest.mark.parametrize("context_type", ["intention", "focus_session"])
async def test_old_metric_preserves_detection_and_persists_without_intervention(
    metric_client, context_type
) -> None:
    h = metric_client
    context_id = h.intention.id
    if context_type == "focus_session":
        focus = FocusSession(
            id=uuid4(),
            profile_id=h.profile.id,
            category="study",
            category_taxonomy_version=VERSION,
            started_at=NOW - timedelta(hours=2),
            planned_duration_seconds=10_800,
            outcome=FocusOutcome.ACTIVE,
        )
        context_id = focus.id
        h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, None, focus, None, None]
    payload = metric_payload(
        NOW - timedelta(seconds=901), **{f"{context_type}_id": str(context_id)}
    )
    response = await h.client.post("/api/v1/usage-metrics", json=payload)

    assert response.status_code == 201
    body = response.json()
    assert body["intervention"] is None
    assert body["replayed"] is False
    metric = body["metric"]
    assert metric["context_type"] == context_type
    assert metric["declared_category"] == "study"
    assert metric["window_end"] == payload["window_end"].replace("+00:00", "Z")
    assert metric["strategy_name"] == settings.detection_strategy_name
    assert metric["strategy_version"] == settings.detection_strategy_version
    assert metric["divergence_detected"] is True
    assert metric["detection_score"] == 1.0
    assert metric["detection_reason"] == "category_divergence"
    h.strategy.evaluate.assert_called_once()
    assert h.strategy.evaluate.call_args.args[0].context_is_valid is True
    stored = h.db.add.call_args.args[0]
    assert isinstance(stored, UsageMetric)
    h.db.add.assert_called_once_with(stored)
    h.db.flush.assert_awaited_once()
    h.db.commit.assert_awaited_once()
    h.db.refresh.assert_not_awaited()
    h.db.get.assert_awaited_once_with(InterventionPreference, h.profile.id, populate_existing=True)
    h.clock.now.assert_called_once_with(UTC)


@pytest.mark.parametrize("age_seconds", [0, 899, 900])
async def test_current_metric_including_exact_boundary_can_create_intervention(
    metric_client, age_seconds
) -> None:
    h = metric_client
    response = await h.client.post(
        "/api/v1/usage-metrics",
        json=metric_payload(NOW - timedelta(seconds=age_seconds), intention_id=str(h.intention.id)),
    )

    assert response.status_code == 201
    assert response.json()["replayed"] is False
    assert response.json()["intervention"]["usage_metric_id"] == response.json()["metric"]["id"]
    assert response.json()["intervention"]["reason_code"] == "category_divergence"
    h.strategy.evaluate.assert_called_once()
    h.db.get.assert_awaited_once_with(InterventionPreference, h.profile.id, populate_existing=True)
    assert h.db.add.call_count == 2
    h.clock.now.assert_called_once_with(UTC)
    rate_limit_query = h.db.scalar.await_args.args[0]
    assert rate_limit_query.compile().params["generated_at_1"] == NOW - timedelta(hours=24)


@pytest.mark.parametrize("offset_hours", [-3, 5.5])
@pytest.mark.parametrize("age_microseconds", [900_000_000, 900_000_001])
async def test_offsets_are_compared_by_utc_instant(
    metric_client, offset_hours, age_microseconds
) -> None:
    h = metric_client
    end = (NOW - timedelta(microseconds=age_microseconds)).astimezone(
        timezone(timedelta(hours=offset_hours))
    )
    response = await h.client.post(
        "/api/v1/usage-metrics",
        json=metric_payload(end, intention_id=str(h.intention.id)),
    )

    assert response.status_code == 201
    assert (response.json()["intervention"] is None) == (age_microseconds > 900_000_000)
    assert datetime.fromisoformat(response.json()["metric"]["window_end"]) == end


async def test_configured_age_limit_is_used(metric_client, monkeypatch) -> None:
    h = metric_client
    monkeypatch.setattr(settings, "metric_intervention_max_age_seconds", 1_800)
    response = await h.client.post(
        "/api/v1/usage-metrics",
        json=metric_payload(NOW - timedelta(seconds=901), intention_id=str(h.intention.id)),
    )
    assert response.status_code == 201
    assert response.json()["intervention"] is not None


@pytest.mark.parametrize("context_state", ["none", "cancelled", "outside_window"])
async def test_old_metric_with_insufficient_context_is_still_stored(
    metric_client, context_state
) -> None:
    h = metric_client
    changes = {}
    if context_state == "none":
        h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, None, None, None]
    else:
        changes["intention_id"] = str(h.intention.id)
        if context_state == "cancelled":
            h.intention.status = IntentionStatus.CANCELLED
        else:
            h.intention.starts_at = NOW
    response = await h.client.post(
        "/api/v1/usage-metrics",
        json=metric_payload(NOW - timedelta(seconds=901), **changes),
    )

    assert response.status_code == 201
    assert response.json()["metric"]["detection_reason"] == "insufficient_context"
    assert response.json()["metric"]["divergence_detected"] is False
    assert response.json()["intervention"] is None
    h.strategy.evaluate.assert_called_once()
    h.db.add.assert_called_once()
    h.db.commit.assert_awaited_once()
    h.db.get.assert_awaited_once_with(InterventionPreference, h.profile.id, populate_existing=True)


@pytest.mark.parametrize("was_old", [False, True])
async def test_identical_replay_returns_original_result_without_reprocessing(
    metric_client, was_old
) -> None:
    h = metric_client
    payload = metric_payload(
        NOW - timedelta(seconds=901 if was_old else 0), intention_id=str(h.intention.id)
    )
    created = await h.client.post("/api/v1/usage-metrics", json=payload)
    assert created.status_code == 201
    added = [call.args[0] for call in h.db.add.call_args_list]
    metric = added[0]
    intervention = None if was_old else added[1]
    h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, metric, intervention]
    h.db.reset_mock()
    h.strategy.reset_mock()
    h.clock.reset_mock()
    h.clock.now.return_value = NOW + timedelta(days=1)

    replay = await h.client.post("/api/v1/usage-metrics", json=payload)

    assert replay.status_code == 200
    assert replay.json() == {**created.json(), "replayed": True}
    h.strategy.evaluate.assert_not_called()
    h.clock.now.assert_not_called()
    h.db.add.assert_not_called()
    h.db.flush.assert_not_awaited()
    h.db.commit.assert_not_awaited()
    h.db.get.assert_not_awaited()
    assert h.db.scalar.await_count == 5
    query = h.db.scalar.await_args_list[2].args[0]
    assert query.compile().params["profile_id_1"] == h.profile.id


async def test_old_metric_client_id_conflict_remains_409(metric_client) -> None:
    h = metric_client
    payload = metric_payload(NOW - timedelta(seconds=901), intention_id=str(h.intention.id))
    assert (await h.client.post("/api/v1/usage-metrics", json=payload)).status_code == 201
    stored = h.db.add.call_args.args[0]
    h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, stored, None]
    h.db.reset_mock()
    h.strategy.reset_mock()
    h.clock.reset_mock()

    response = await h.client.post(
        "/api/v1/usage-metrics", json={**payload, "observed_duration_seconds": 500}
    )

    assert response.status_code == 409
    assert response.json()["error"]["code"] == "conflict"
    h.strategy.evaluate.assert_not_called()
    h.clock.now.assert_not_called()
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()


@pytest.mark.parametrize("context_field", ["intention_id", "focus_session_id"])
async def test_old_metric_requires_existing_owned_context(metric_client, context_field) -> None:
    h = metric_client
    context_id = uuid4()
    h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, None, None, None]
    response = await h.client.post(
        "/api/v1/usage-metrics",
        json=metric_payload(NOW - timedelta(hours=1), **{context_field: str(context_id)}),
    )

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "not_found"
    statement = h.db.scalar.await_args.args[0]
    assert statement.compile().params == {"id_1": context_id, "profile_id_1": h.profile.id}
    h.strategy.evaluate.assert_not_called()
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()
    h.db.get.assert_not_awaited()


@pytest.mark.parametrize("action", [None, ConsentAction.REVOKED])
async def test_old_metric_without_active_consent_is_rejected_before_storage(
    metric_client, action
) -> None:
    h = metric_client
    h.db.scalar.side_effect = [
        h.profile.id,
        h.session.id,
        None if action is None else ConsentEvent(action=action),
    ]
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW - timedelta(days=1))
    )

    assert response.status_code == 403
    assert response.json()["error"]["code"] == "usage_metrics_consent_required"
    h.strategy.evaluate.assert_not_called()
    h.clock.now.assert_not_called()
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()
    assert h.db.scalar.await_count == 3


@pytest.mark.parametrize("token", [None, "invalid-session"])
async def test_old_metric_still_requires_authentication(metric_client, token) -> None:
    h = metric_client
    h.app.dependency_overrides.pop(get_current_profile)
    h.app.dependency_overrides.pop(get_current_session)
    h.db.scalar.side_effect = [None]
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    response = await h.client.post(
        "/api/v1/usage-metrics", headers=headers, json=metric_payload(NOW - timedelta(days=1))
    )

    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    h.strategy.evaluate.assert_not_called()
    h.db.add.assert_not_called()


async def test_future_metric_keeps_clock_skew_validation(metric_client) -> None:
    h = metric_client
    end = datetime.now(UTC) + timedelta(seconds=settings.metric_max_clock_skew_seconds + 60)
    response = await h.client.post("/api/v1/usage-metrics", json=metric_payload(end))

    assert response.status_code == 422
    assert "window_end is too far in the future" in response.text
    h.db.scalar.assert_not_awaited()
    h.strategy.evaluate.assert_not_called()
    h.db.add.assert_not_called()


@pytest.mark.parametrize("restriction", ["paused", "quiet", "disabled", "limit", "missing"])
async def test_current_metrics_keep_intervention_preferences(metric_client, restriction) -> None:
    h = metric_client
    preference = h.db.get.return_value
    if restriction == "paused":
        preference.paused_until = NOW + timedelta(hours=1)
    elif restriction == "quiet":
        preference.quiet_start = time(0, 0)
        preference.quiet_end = time(23, 59, 59, 999999)
    elif restriction == "disabled":
        preference.max_per_24_hours = 0
    elif restriction == "limit":
        h.db.scalar.side_effect = [
            h.profile.id,
            h.session.id,
            h.consent,
            None,
            h.intention,
            None,
            None,
            4,
        ]
    else:
        h.db.get.return_value = None
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )

    assert response.status_code == 201
    assert response.json()["metric"]["divergence_detected"] is True
    assert response.json()["intervention"] is None
    h.db.add.assert_called_once()
    h.db.get.assert_awaited_once_with(InterventionPreference, h.profile.id, populate_existing=True)


@pytest.mark.parametrize("value", [59, 86_401])
def test_metric_age_configuration_rejects_out_of_range_values(monkeypatch, value) -> None:
    monkeypatch.setenv("METRIC_INTERVENTION_MAX_AGE_SECONDS", str(value))
    with pytest.raises(ValidationError) as exc:
        Settings(_env_file=None)
    assert exc.value.errors()[0]["loc"] == ("metric_intervention_max_age_seconds",)


@pytest.mark.parametrize("value", [60, 900, 86_400])
def test_metric_age_configuration_accepts_range_boundaries(monkeypatch, value) -> None:
    monkeypatch.setenv("METRIC_INTERVENTION_MAX_AGE_SECONDS", str(value))
    assert Settings(_env_file=None).metric_intervention_max_age_seconds == value


def test_metric_age_configuration_defaults_to_900(monkeypatch) -> None:
    monkeypatch.delenv("METRIC_INTERVENTION_MAX_AGE_SECONDS", raising=False)
    assert Settings(_env_file=None).metric_intervention_max_age_seconds == 900


@pytest.mark.parametrize(
    ("first_offset", "replay_offset"),
    [(0, -3), (-3, 0)],
)
async def test_equivalent_time_offsets_are_idempotent(
    metric_client, first_offset, replay_offset
) -> None:
    h = metric_client

    base_payload = metric_payload(
        NOW - timedelta(seconds=901),
        intention_id=str(h.intention.id),
    )

    first_payload = metric_payload_at_offset(base_payload, first_offset)
    replay_payload = metric_payload_at_offset(base_payload, replay_offset)

    created = await h.client.post(
        "/api/v1/usage-metrics",
        json=first_payload,
    )

    assert created.status_code == 201

    stored = h.db.add.call_args.args[0]

    h.db.scalar.side_effect = [
        h.profile.id,
        h.session.id,
        h.consent,
        stored,
        None,
    ]

    h.db.reset_mock()
    h.strategy.reset_mock()

    replay = await h.client.post(
        "/api/v1/usage-metrics",
        json=replay_payload,
    )

    assert replay.status_code == 200
    assert replay.json() == {**created.json(), "replayed": True}

    h.strategy.evaluate.assert_not_called()
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()
    h.db.flush.assert_not_awaited()


async def test_different_time_instants_keep_idempotency_conflict(
    metric_client,
) -> None:
    h = metric_client

    payload = metric_payload(
        NOW - timedelta(seconds=901),
        intention_id=str(h.intention.id),
    )

    created = await h.client.post(
        "/api/v1/usage-metrics",
        json=payload,
    )

    assert created.status_code == 201

    stored = h.db.add.call_args.args[0]

    h.db.scalar.side_effect = [
        h.profile.id,
        h.session.id,
        h.consent,
        stored,
        None,
    ]

    h.db.reset_mock()
    h.strategy.reset_mock()

    changed_payload = metric_payload_at_offset(payload, -3)

    for field in ("window_start", "window_end"):
        changed_payload[field] = (
            datetime.fromisoformat(str(changed_payload[field])) + timedelta(seconds=1)
        ).isoformat()

    response = await h.client.post(
        "/api/v1/usage-metrics",
        json=changed_payload,
    )

    assert response.status_code == 409
    assert response.json()["error"]["code"] == "conflict"

    h.strategy.evaluate.assert_not_called()
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()
