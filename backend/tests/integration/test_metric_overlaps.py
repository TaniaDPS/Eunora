import asyncio
from datetime import timedelta
from unittest.mock import Mock
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.dialects import postgresql
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.db.session import get_db
from app.main import app
from app.models import Intervention, UsageMetric
from app.services import metrics
from app.services.detection import get_detection_strategy
from app.services.summaries import build_weekly_summary
from tests.integration.test_old_metrics import (
    anonymous_session,
    authorization,
    consent,
    metric_payload,
)
from tests.integration.test_old_metrics import owned_context as owned_context

pytestmark = pytest.mark.integration
OVERLAP_ERROR = {
    "error": {"code": "conflict", "message": "Usage metric window overlaps existing data"}
}


@pytest.fixture
def detector_spy(monkeypatch):
    strategy = Mock(wraps=get_detection_strategy())
    monkeypatch.setitem(app.dependency_overrides, get_detection_strategy, lambda: strategy)
    return strategy


def window_payload(start, end, **changes):
    return metric_payload(
        end,
        window_start=start.isoformat(),
        observed_duration_seconds=min(600, int((end - start).total_seconds())),
        **changes,
    )


@pytest.mark.parametrize(
    ("start_minutes", "end_minutes"),
    [(-10, 0), (-15, -5), (-5, 5), (-8, -2), (-15, 5)],
    ids=["exact", "overlaps_start", "overlaps_end", "contained", "contains"],
)
@pytest.mark.parametrize("old", [False, True])
async def test_overlap_rejects_without_detection_persistence_or_duplicate_intervention(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    owned_context,
    detector_spy,
    start_minutes,
    end_minutes,
    old,
) -> None:
    h = owned_context
    end = h.now - timedelta(seconds=1_801 if old else 300)
    original = metric_payload(end, intention_id=h.intention_id)
    created = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=original
    )
    assert created.status_code == 201
    assert (created.json()["intervention"] is None) == old
    detector_spy.reset_mock()
    h.clock.reset_mock()
    payload = window_payload(
        end + timedelta(minutes=start_minutes),
        end + timedelta(minutes=end_minutes),
        intention_id=h.intention_id,
    )
    assert payload["client_metric_id"] != original["client_metric_id"]
    rejected = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=payload
    )

    assert rejected.status_code == 409
    assert rejected.json() == OVERLAP_ERROR
    detector_spy.evaluate.assert_not_called()
    h.clock.now.assert_not_called()
    listed = await client.get("/api/v1/usage-metrics", headers=authorization(h.token))
    assert listed.json() == [created.json()["metric"]]
    async with session_factory() as session:
        assert (
            await session.scalar(
                select(func.count(Intervention.id)).where(Intervention.profile_id == h.profile_id)
            )
        ) == (0 if old else 1)
        summary = await build_weekly_summary(
            session, h.profile_id, period_end=h.now + timedelta(seconds=1)
        )
        assert summary.observed_usage_seconds == 600


@pytest.mark.parametrize("before", [False, True])
async def test_adjacent_windows_are_stored(
    client: httpx.AsyncClient, session_factory, owned_context, before
) -> None:
    h = owned_context
    end = h.now - timedelta(minutes=10)
    created = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json=metric_payload(end, intention_id=h.intention_id),
    )
    assert created.status_code == 201
    adjacent_end = end - timedelta(minutes=10) if before else h.now
    accepted = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json=metric_payload(adjacent_end, intention_id=h.intention_id),
    )

    assert accepted.status_code == 201
    assert accepted.json()["replayed"] is False
    async with session_factory() as session:
        assert (
            await session.scalar(
                select(func.count(UsageMetric.id)).where(UsageMetric.profile_id == h.profile_id)
            )
        ) == 2
        summary = await build_weekly_summary(
            session, h.profile_id, period_end=h.now + timedelta(seconds=1)
        )
        assert summary.observed_usage_seconds == 1_200


async def test_same_window_in_different_observed_categories_is_allowed(
    client: httpx.AsyncClient, owned_context
) -> None:
    h = owned_context
    original = metric_payload(h.now, intention_id=h.intention_id)
    first = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=original
    )
    second = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json={**original, "client_metric_id": str(uuid4()), "observed_category": "work"},
    )

    assert first.status_code == second.status_code == 201
    assert first.json()["metric"]["id"] != second.json()["metric"]["id"]


async def test_same_window_in_different_profiles_is_allowed(
    client: httpx.AsyncClient, owned_context
) -> None:
    h = owned_context
    _, other_token = await anonymous_session(client)
    await consent(client, other_token)
    original = metric_payload(h.now)
    first = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=original
    )
    second = await client.post(
        "/api/v1/usage-metrics", headers=authorization(other_token), json=original
    )

    assert first.status_code == second.status_code == 201
    assert first.json()["metric"]["id"] != second.json()["metric"]["id"]
    for token, response in [(h.token, first), (other_token, second)]:
        listed = await client.get("/api/v1/usage-metrics", headers=authorization(token))
        assert listed.json() == [response.json()["metric"]]


async def test_switching_from_intention_to_focus_does_not_bypass_overlap(
    client: httpx.AsyncClient, owned_context
) -> None:
    h = owned_context
    created = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json=metric_payload(h.now, intention_id=h.intention_id),
    )
    assert created.status_code == 201
    rejected = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json=metric_payload(h.now, focus_session_id=h.focus_session_id),
    )
    assert rejected.status_code == 409
    assert rejected.json() == OVERLAP_ERROR


async def test_idempotency_precedes_overlap_and_preserves_original_intervention(
    client: httpx.AsyncClient, owned_context, detector_spy
) -> None:
    h = owned_context
    original = metric_payload(h.now, intention_id=h.intention_id)
    created = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=original
    )
    assert created.status_code == 201
    detector_spy.reset_mock()
    replay = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=original
    )
    assert replay.status_code == 200
    assert replay.json() == {**created.json(), "replayed": True}
    conflict = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json={**original, "observed_duration_seconds": 500},
    )
    assert conflict.status_code == 409
    assert conflict.json()["error"]["message"] == (
        "client_metric_id was already used with different content"
    )
    detector_spy.evaluate.assert_not_called()


@pytest.mark.parametrize("case", ["different_ids", "identical_retry", "changed_retry"])
async def test_concurrent_requests_are_serialized_without_duplicate_summary_duration(
    client: httpx.AsyncClient,
    integration_engine,
    session_factory,
    owned_context,
    detector_spy,
    monkeypatch,
    case,
) -> None:
    h = owned_context
    first_lock_acquired = asyncio.Event()
    second_lock_requested = asyncio.Event()
    events = []
    lock_requests = []
    original_context = metrics._resolve_context

    async def hold_first_transaction_until_second_lock_attempt(db, profile_id, payload):
        if not first_lock_acquired.is_set():
            first_lock_acquired.set()
            await asyncio.wait_for(
                second_lock_requested.wait(),
                timeout=10,
            )

        return await original_context(db, profile_id, payload)

    class TrackingSession(AsyncSession):
        async def scalar(self, statement, *args, **kwargs):
            sql = str(statement.compile(dialect=postgresql.dialect()))
            is_profile_lock = "FROM anonymous_profiles" in sql and sql.endswith("FOR UPDATE")
            if is_profile_lock:
                lock_requests.append(self)
                events.append((id(self), "lock_requested"))
                if len(lock_requests) == 2:
                    second_lock_requested.set()
            value = await super().scalar(statement, *args, **kwargs)
            if is_profile_lock:
                events.append((id(self), "lock_acquired"))
            return value

        async def commit(self):
            events.append((id(self), "commit_started"))
            await super().commit()

    concurrent_factory = async_sessionmaker(
        integration_engine, class_=TrackingSession, expire_on_commit=False
    )

    async def concurrent_db():
        async with concurrent_factory() as session:
            yield session

    monkeypatch.setattr(
        metrics, "_resolve_context", hold_first_transaction_until_second_lock_attempt
    )
    monkeypatch.setitem(app.dependency_overrides, get_db, concurrent_db)
    first_payload = metric_payload(h.now, intention_id=h.intention_id)
    if case == "different_ids":
        second_payload = metric_payload(h.now - timedelta(seconds=60), intention_id=h.intention_id)
    elif case == "identical_retry":
        second_payload = dict(first_payload)
    else:
        second_payload = {**first_payload, "observed_duration_seconds": 500}

    tasks = []

    try:
        first_task = asyncio.create_task(
            client.post(
                "/api/v1/usage-metrics",
                headers=authorization(h.token),
                json=first_payload,
            )
        )
        tasks.append(first_task)

        await asyncio.wait_for(
            first_lock_acquired.wait(),
            timeout=10,
        )

        second_task = asyncio.create_task(
            client.post(
                "/api/v1/usage-metrics",
                headers=authorization(h.token),
                json=second_payload,
            )
        )
        tasks.append(second_task)

        responses = await asyncio.wait_for(
            asyncio.gather(*tasks),
            timeout=30,
        )

    finally:
        for task in tasks:
            if not task.done():
                task.cancel()

        await asyncio.gather(
            *tasks,
            return_exceptions=True,
        )

    expected_other_status = 200 if case == "identical_retry" else 409
    assert sorted(response.status_code for response in responses) == sorted(
        [201, expected_other_status]
    )
    created = next(response for response in responses if response.status_code == 201)
    other = next(
        response for response in responses if response.status_code == expected_other_status
    )
    if case == "different_ids":
        assert other.json() == OVERLAP_ERROR
    elif case == "identical_retry":
        assert other.json() == {**created.json(), "replayed": True}
    else:
        assert other.json()["error"]["message"] == (
            "client_metric_id was already used with different content"
        )
    assert len(lock_requests) == 2
    first_acquired, second_acquired = [
        session_id for session_id, event in events if event == "lock_acquired"
    ]
    assert events.index((first_acquired, "commit_started")) < events.index(
        (second_acquired, "lock_acquired")
    )
    assert [event for _, event in events].count("commit_started") == 1
    detector_spy.evaluate.assert_called_once()
    async with session_factory() as session:
        stored = await session.scalars(
            select(UsageMetric).where(UsageMetric.profile_id == h.profile_id)
        )
        records = list(stored)
        assert len(records) == 1
        assert records[0].id == UUID(created.json()["metric"]["id"])
        count = await session.scalar(
            select(func.count(Intervention.id)).where(Intervention.profile_id == h.profile_id)
        )
        assert count in (0, 1)
        summary = await build_weekly_summary(
            session, h.profile_id, period_end=h.now + timedelta(seconds=1)
        )
        assert (
            summary.observed_usage_seconds == created.json()["metric"]["observed_duration_seconds"]
        )
