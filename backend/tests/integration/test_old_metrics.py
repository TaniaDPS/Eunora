from datetime import UTC, datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import settings
from app.core.security import generate_session_token
from app.models import FocusSession, Intervention, UsageMetric
from app.services import metrics

pytestmark = pytest.mark.integration
VERSION = "categories-provisional-v1"


@pytest.mark.parametrize("coverage", [False, True, None])
async def test_capture_coverage_roundtrips_and_category_windows_can_coexist(
    client, session_factory, owned_context, coverage
) -> None:
    h = owned_context
    payload = metric_payload(
        h.now,
        focus_session_id=h.focus_session_id,
        coverage_complete=coverage,
        observed_duration_seconds=300,
    )
    first = await client.post("/api/v1/usage-metrics", headers=authorization(h.token), json=payload)
    assert first.status_code == 201
    assert first.json()["metric"]["coverage_complete"] is coverage
    if coverage is False:
        assert first.json()["intervention"] is None
        async with session_factory() as session:
            stored = await session.get(UsageMetric, UUID(first.json()["metric"]["id"]))
            assert stored.coverage_complete is False
            assert stored.feature_snapshot is None
            assert stored.feature_exclusion_reason == "invalid_context"
    second = {**payload, "client_metric_id": str(uuid4()), "observed_category": "video"}
    assert (
        await client.post("/api/v1/usage-metrics", headers=authorization(h.token), json=second)
    ).status_code == 201
    replay = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=payload
    )
    assert replay.status_code == 200
    assert replay.json()["replayed"] is True
    assert (
        await client.post(
            "/api/v1/usage-metrics",
            headers=authorization(h.token),
            json={**payload, "coverage_complete": not coverage},
        )
    ).status_code == 409


async def anonymous_session(client: httpx.AsyncClient) -> tuple[UUID, str]:
    response = await client.post(
        "/api/v1/sessions/anonymous",
        json={
            "privacy_notice_acknowledged": True,
            "privacy_notice_version": settings.privacy_notice_version,
            "client_session_token": generate_session_token(),
        },
    )
    assert response.status_code == 201
    body = response.json()
    return UUID(body["profile_id"]), body["session_token"]


def authorization(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


async def consent(client: httpx.AsyncClient, token: str, action: str = "granted") -> None:
    response = await client.post(
        "/api/v1/privacy/consent-events",
        headers=authorization(token),
        json={
            "consent_type": "usage_metrics_processing",
            "action": action,
            "notice_version": settings.usage_metrics_notice_version,
        },
    )
    assert response.status_code == 201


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


@pytest.fixture
async def owned_context(client: httpx.AsyncClient, session_factory, monkeypatch) -> SimpleNamespace:
    now = datetime.now(UTC)
    clock = Mock()
    clock.now.return_value = now
    monkeypatch.setattr(metrics, "datetime", clock)
    monkeypatch.setattr(settings, "metric_intervention_max_age_seconds", 900)
    profile_id, token = await anonymous_session(client)
    await consent(client, token)
    response = await client.post(
        "/api/v1/intentions",
        headers=authorization(token),
        json={
            "category": "study",
            "category_taxonomy_version": VERSION,
            "starts_at": (now - timedelta(hours=2)).isoformat(),
            "ends_at": (now + timedelta(hours=1)).isoformat(),
        },
    )
    assert response.status_code == 201
    async with session_factory() as session:
        focus = FocusSession(
            profile_id=profile_id,
            category="study",
            category_taxonomy_version=VERSION,
            started_at=now - timedelta(hours=2),
            planned_duration_seconds=10_800,
        )
        session.add(focus)
        await session.commit()
    return SimpleNamespace(
        now=now,
        clock=clock,
        profile_id=profile_id,
        token=token,
        intention_id=response.json()["id"],
        focus_session_id=str(focus.id),
    )


@pytest.mark.parametrize("context_field", ["intention_id", "focus_session_id"])
async def test_old_metric_is_stored_with_historical_detection_and_no_intervention(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    owned_context,
    context_field,
) -> None:
    h = owned_context
    end = h.now - timedelta(seconds=901)
    payload = metric_payload(end, **{context_field: getattr(h, context_field)})
    created = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=payload
    )

    assert created.status_code == 201
    body = created.json()
    assert body["intervention"] is None
    assert body["replayed"] is False
    assert body["metric"]["divergence_detected"] is True
    assert body["metric"]["detection_reason"] == "category_divergence"
    assert body["metric"]["detection_score"] == 1.0
    async with session_factory() as session:
        stored = await session.get(UsageMetric, UUID(body["metric"]["id"]))
        assert stored is not None
        assert stored.profile_id == h.profile_id
        assert stored.window_end == end
        assert stored.strategy_name == settings.detection_strategy_name
        assert stored.strategy_version == settings.detection_strategy_version
        assert stored.divergence_detected is True
        assert stored.detection_score == 1.0
        assert stored.detection_reason == "category_divergence"
        assert (
            await session.scalar(
                select(func.count(Intervention.id)).where(Intervention.profile_id == h.profile_id)
            )
        ) == 0
    listed = await client.get("/api/v1/usage-metrics", headers=authorization(h.token))
    assert listed.status_code == 200
    assert listed.json() == [body["metric"]]


@pytest.mark.parametrize("offset_hours", [0, -3, 5.5])
@pytest.mark.parametrize("age_microseconds", [0, 900_000_000, 900_000_001])
async def test_age_boundary_and_offsets_with_postgresql(
    client: httpx.AsyncClient, session_factory, owned_context, offset_hours, age_microseconds
) -> None:
    h = owned_context
    end = (h.now - timedelta(microseconds=age_microseconds)).astimezone(
        timezone(timedelta(hours=offset_hours))
    )
    response = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json=metric_payload(end, intention_id=h.intention_id),
    )

    assert response.status_code == 201
    body = response.json()
    expected_count = 0 if age_microseconds > 900_000_000 else 1
    assert (body["intervention"] is not None) == bool(expected_count)
    assert datetime.fromisoformat(body["metric"]["window_end"]) == end
    async with session_factory() as session:
        assert (
            await session.scalar(
                select(func.count(Intervention.id)).where(Intervention.profile_id == h.profile_id)
            )
        ) == expected_count


@pytest.mark.parametrize("was_old", [False, True])
async def test_replay_preserves_original_metric_and_intervention_without_duplicates(
    client: httpx.AsyncClient, session_factory, owned_context, was_old
) -> None:
    h = owned_context
    payload = metric_payload(
        h.now - timedelta(seconds=901 if was_old else 0), intention_id=h.intention_id
    )
    created = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=payload
    )
    assert created.status_code == 201
    h.clock.reset_mock()
    h.clock.now.return_value = h.now + timedelta(days=1)
    replay = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=payload
    )

    assert replay.status_code == 200
    assert replay.json() == {**created.json(), "replayed": True}
    h.clock.now.assert_not_called()
    async with session_factory() as session:
        assert (
            await session.scalar(
                select(func.count(UsageMetric.id)).where(UsageMetric.profile_id == h.profile_id)
            )
        ) == 1
        assert (
            await session.scalar(
                select(func.count(Intervention.id)).where(Intervention.profile_id == h.profile_id)
            )
        ) == (0 if was_old else 1)


async def test_old_metric_reused_id_with_different_content_is_409(
    client: httpx.AsyncClient, owned_context
) -> None:
    h = owned_context
    payload = metric_payload(h.now - timedelta(seconds=901), intention_id=h.intention_id)
    created = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=payload
    )
    assert created.status_code == 201
    changed = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json={**payload, "observed_duration_seconds": 500},
    )
    assert changed.status_code == 409
    listed = await client.get("/api/v1/usage-metrics", headers=authorization(h.token))
    assert listed.json() == [created.json()["metric"]]


@pytest.mark.parametrize("context_field", ["intention_id", "focus_session_id"])
@pytest.mark.parametrize("foreign", [False, True])
async def test_old_metric_missing_or_foreign_context_remains_404(
    client: httpx.AsyncClient, owned_context, context_field, foreign
) -> None:
    h = owned_context
    token = h.token
    context_id = str(uuid4())
    if foreign:
        _, token = await anonymous_session(client)
        await consent(client, token)
        context_id = getattr(h, context_field)
    response = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(token),
        json=metric_payload(h.now - timedelta(hours=1), **{context_field: context_id}),
    )

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "not_found"
    listed = await client.get("/api/v1/usage-metrics", headers=authorization(token))
    assert listed.json() == []


@pytest.mark.parametrize("revoked", [False, True])
async def test_old_metric_without_consent_is_not_stored(
    client: httpx.AsyncClient, owned_context, revoked
) -> None:
    _, token = await anonymous_session(client)
    if revoked:
        await consent(client, token)
        await consent(client, token, "revoked")
    response = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(token),
        json=metric_payload(owned_context.now - timedelta(days=1)),
    )

    assert response.status_code == 403
    assert response.json()["error"]["code"] == "usage_metrics_consent_required"
    listed = await client.get("/api/v1/usage-metrics", headers=authorization(token))
    assert listed.json() == []


async def test_future_metric_keeps_clock_skew_rejection(
    client: httpx.AsyncClient, owned_context
) -> None:
    h = owned_context
    end = datetime.now(UTC) + timedelta(seconds=settings.metric_max_clock_skew_seconds + 60)
    response = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json=metric_payload(end, intention_id=h.intention_id),
    )
    assert response.status_code == 422
    assert "window_end is too far in the future" in response.text
    listed = await client.get("/api/v1/usage-metrics", headers=authorization(h.token))
    assert listed.json() == []
