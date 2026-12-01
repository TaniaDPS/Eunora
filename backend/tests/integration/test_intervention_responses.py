import asyncio
from datetime import UTC, datetime, timedelta
from unittest.mock import Mock
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import settings
from app.core.security import generate_session_token
from app.domain.enums import ConsentType, InterventionStatus
from app.models import (
    Intervention,
    InterventionFeedback,
    InterventionResponseEvent,
)
from app.services import interventions
from app.services.consents import current_notice_version

pytestmark = pytest.mark.integration

TAXONOMY_VERSION = "categories-provisional-v1"


async def test_detail_history_and_feedback_survive_reopening_without_changing_detector(
    client, session_factory, monkeypatch
):
    _, intervention_id, token = await create_intervention(client)
    path = f"/api/v1/interventions/{intervention_id}"
    headers = authorization(token)
    before = await client.get(path, headers=headers)
    assert before.status_code == 200
    assert (await client.get(f"{path}/feedback", headers=headers)).json() is None
    until = datetime.now(UTC) + timedelta(minutes=10)
    postponed = {
        "client_response_id": str(uuid4()),
        "action": "postponed",
        "postponed_until": until.isoformat(),
    }
    assert (
        await client.post(f"{path}/responses", headers=headers, json=postponed)
    ).status_code == 200
    clock = Mock(wraps=datetime)
    clock.now.return_value = until + timedelta(seconds=1)
    with monkeypatch.context() as patch:
        patch.setattr(interventions, "datetime", clock)
        final = {"client_response_id": str(uuid4()), "action": "intentional_use"}
        assert (
            await client.post(f"{path}/responses", headers=headers, json=final)
        ).status_code == 200
    # A lost postponement response can replay after a newer action; its UUID stays identifiable.
    replay = await client.post(f"{path}/responses", headers=headers, json=postponed)
    assert replay.status_code == 200 and replay.json()["status"] == "intentional_use"
    history = await client.get(f"{path}/responses", headers=headers)
    assert history.status_code == 200
    assert [event["client_response_id"] for event in history.json()] == [
        postponed["client_response_id"],
        final["client_response_id"],
    ]
    feedback = {"rating": "incorrect", "false_positive": True}
    saved = await client.put(f"{path}/feedback", headers=headers, json=feedback)
    retried = await client.put(f"{path}/feedback", headers=headers, json=feedback)
    read = await client.get(f"{path}/feedback", headers=headers)
    assert saved.status_code == retried.status_code == read.status_code == 200
    assert saved.json() == retried.json() == read.json()
    reopened = await client.get(path, headers=headers)
    assert reopened.json()["status"] == "intentional_use"
    for field in ("usage_metric_id", "strategy_name", "strategy_version", "score", "explanation"):
        assert reopened.json()[field] == before.json()[field]
    assert await count_response_events(session_factory, intervention_id) == 2


async def test_detail_and_feedback_reads_require_same_owner(client):
    _, intervention_id, token = await create_intervention(client)
    _, other = await create_session(client)
    for suffix in ("", "/feedback", "/responses"):
        path = f"/api/v1/interventions/{intervention_id}{suffix}"
        assert (await client.get(path)).status_code == 401
        assert (await client.get(path, headers=authorization(other))).status_code == 404
        missing = f"/api/v1/interventions/{uuid4()}{suffix}"
        assert (await client.get(missing, headers=authorization(token))).status_code == 404


def authorization(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


async def create_session(
    client: httpx.AsyncClient,
) -> tuple[UUID, str]:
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


async def create_intervention(
    client: httpx.AsyncClient,
) -> tuple[UUID, UUID, str]:
    profile_id, token = await create_session(client)
    headers = authorization(token)

    consent = await client.post(
        "/api/v1/privacy/consent-events",
        headers=headers,
        json={
            "consent_type": "usage_metrics_processing",
            "action": "granted",
            "notice_version": current_notice_version(ConsentType.USAGE_METRICS_PROCESSING),
        },
    )
    assert consent.status_code == 201

    now = datetime.now(UTC)

    intention = await client.post(
        "/api/v1/intentions",
        headers=headers,
        json={
            "category": "study",
            "category_taxonomy_version": TAXONOMY_VERSION,
            "starts_at": (now - timedelta(hours=1)).isoformat(),
            "ends_at": (now + timedelta(hours=1)).isoformat(),
        },
    )
    assert intention.status_code == 201

    metric = await client.post(
        "/api/v1/usage-metrics",
        headers=headers,
        json={
            "client_metric_id": str(uuid4()),
            "intention_id": intention.json()["id"],
            "observed_category": "social",
            "category_taxonomy_version": TAXONOMY_VERSION,
            "window_start": (now - timedelta(minutes=20)).isoformat(),
            "window_end": now.isoformat(),
            "observed_duration_seconds": 600,
            "opening_count": 4,
        },
    )
    assert metric.status_code == 201

    intervention = metric.json()["intervention"]
    assert intervention is not None

    return profile_id, UUID(intervention["id"]), token


async def count_response_events(
    session_factory: async_sessionmaker[AsyncSession],
    intervention_id: UUID,
) -> int:
    async with session_factory() as session:
        count = await session.scalar(
            select(func.count(InterventionResponseEvent.id)).where(
                InterventionResponseEvent.intervention_id == intervention_id
            )
        )

    return count or 0


async def test_normal_intervention_response_creates_one_event(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    profile_id, intervention_id, token = await create_intervention(client)
    client_response_id = uuid4()

    response = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=authorization(token),
        json={
            "client_response_id": str(client_response_id),
            "action": "accepted",
        },
    )

    assert response.status_code == 200
    assert response.json()["status"] == "accepted"
    assert await count_response_events(session_factory, intervention_id) == 1

    async with session_factory() as session:
        event = await session.scalar(
            select(InterventionResponseEvent).where(
                InterventionResponseEvent.intervention_id == intervention_id
            )
        )

        assert event is not None
        assert event.profile_id == profile_id
        assert event.client_response_id == client_response_id
        assert event.action == InterventionStatus.ACCEPTED


async def test_identical_retry_returns_200_and_does_not_duplicate_event(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    _, intervention_id, token = await create_intervention(client)
    client_response_id = uuid4()
    payload = {
        "client_response_id": str(client_response_id),
        "action": "accepted",
    }

    first = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=authorization(token),
        json=payload,
    )
    retry = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=authorization(token),
        json=payload,
    )

    assert first.status_code == 200
    assert retry.status_code == 200
    assert first.json()["id"] == retry.json()["id"]
    assert retry.json()["status"] == "accepted"
    assert await count_response_events(session_factory, intervention_id) == 1


async def test_same_client_response_id_with_different_content_returns_409(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    _, intervention_id, token = await create_intervention(client)
    client_response_id = uuid4()

    accepted = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=authorization(token),
        json={
            "client_response_id": str(client_response_id),
            "action": "accepted",
        },
    )
    assert accepted.status_code == 200

    async with session_factory() as session:
        original = await session.get(Intervention, intervention_id)

        assert original is not None
        original_status = original.status
        original_responded_at = original.responded_at
        original_postponed_until = original.postponed_until

    conflict = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=authorization(token),
        json={
            "client_response_id": str(client_response_id),
            "action": "rejected",
        },
    )

    assert conflict.status_code == 409
    assert await count_response_events(session_factory, intervention_id) == 1

    async with session_factory() as session:
        unchanged = await session.get(Intervention, intervention_id)

        assert unchanged is not None
        assert unchanged.status == original_status
        assert unchanged.responded_at == original_responded_at
        assert unchanged.postponed_until == original_postponed_until


async def test_other_profile_cannot_respond_to_intervention(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    _, intervention_id, _ = await create_intervention(client)
    _, other_token = await create_session(client)

    response = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=authorization(other_token),
        json={
            "client_response_id": str(uuid4()),
            "action": "accepted",
        },
    )

    assert response.status_code == 404
    assert await count_response_events(session_factory, intervention_id) == 0


async def test_concurrent_identical_responses_create_only_one_event(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    _, intervention_id, token = await create_intervention(client)
    client_response_id = uuid4()
    start = asyncio.Event()

    payload = {
        "client_response_id": str(client_response_id),
        "action": "accepted",
    }

    async def send_response() -> httpx.Response:
        await start.wait()
        return await client.post(
            f"/api/v1/interventions/{intervention_id}/responses",
            headers=authorization(token),
            json=payload,
        )

    first_task = asyncio.create_task(send_response())
    second_task = asyncio.create_task(send_response())

    await asyncio.sleep(0)
    start.set()

    first, second = await asyncio.gather(first_task, second_task)

    assert first.status_code == 200
    assert second.status_code == 200
    assert first.json()["status"] == "accepted"
    assert second.json()["status"] == "accepted"
    assert await count_response_events(session_factory, intervention_id) == 1

    async with session_factory() as session:
        event = await session.scalar(
            select(InterventionResponseEvent).where(
                InterventionResponseEvent.intervention_id == intervention_id
            )
        )

        assert event is not None
        assert event.client_response_id == client_response_id
        assert event.action == InterventionStatus.ACCEPTED


async def test_concurrent_different_responses_only_one_modifies_intervention(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    _, intervention_id, token = await create_intervention(client)
    start = asyncio.Event()

    payloads = [
        {
            "client_response_id": str(uuid4()),
            "action": "accepted",
        },
        {
            "client_response_id": str(uuid4()),
            "action": "rejected",
        },
    ]

    async def send_response(payload: dict[str, str]) -> httpx.Response:
        await start.wait()
        return await client.post(
            f"/api/v1/interventions/{intervention_id}/responses",
            headers=authorization(token),
            json=payload,
        )

    tasks = [asyncio.create_task(send_response(payload)) for payload in payloads]

    await asyncio.sleep(0)
    start.set()

    responses = await asyncio.gather(*tasks)
    status_codes = sorted(response.status_code for response in responses)

    assert status_codes == [200, 409]
    assert await count_response_events(session_factory, intervention_id) == 1

    successful_index = next(
        index for index, response in enumerate(responses) if response.status_code == 200
    )
    successful_payload = payloads[successful_index]

    async with session_factory() as session:
        intervention = await session.get(Intervention, intervention_id)
        event = await session.scalar(
            select(InterventionResponseEvent).where(
                InterventionResponseEvent.intervention_id == intervention_id
            )
        )

        assert intervention is not None
        assert event is not None

        expected_status = InterventionStatus(successful_payload["action"])
        expected_client_response_id = UUID(successful_payload["client_response_id"])

        assert intervention.status == expected_status
        assert intervention.responded_at is not None
        assert event.action == expected_status
        assert event.client_response_id == expected_client_response_id
        assert event.responded_at == intervention.responded_at


async def test_concurrent_feedback_requests_leave_only_one_record(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    profile_id, intervention_id, token = await create_intervention(client)
    start = asyncio.Event()

    payloads = [
        {
            "rating": "useful",
            "false_positive": False,
        },
        {
            "rating": "incorrect",
            "false_positive": True,
        },
    ]

    async def send_feedback(payload: dict[str, object]) -> httpx.Response:
        await start.wait()
        return await client.put(
            f"/api/v1/interventions/{intervention_id}/feedback",
            headers=authorization(token),
            json=payload,
        )

    tasks = [asyncio.create_task(send_feedback(payload)) for payload in payloads]

    await asyncio.sleep(0)
    start.set()

    responses = await asyncio.gather(*tasks)

    assert [response.status_code for response in responses] == [200, 200]

    async with session_factory() as session:
        feedback_count = await session.scalar(
            select(func.count(InterventionFeedback.id)).where(
                InterventionFeedback.profile_id == profile_id,
                InterventionFeedback.intervention_id == intervention_id,
            )
        )
        feedback = await session.scalar(
            select(InterventionFeedback).where(
                InterventionFeedback.profile_id == profile_id,
                InterventionFeedback.intervention_id == intervention_id,
            )
        )

        assert feedback_count == 1
        assert feedback is not None

        stored_content = {
            "rating": feedback.rating.value,
            "false_positive": feedback.false_positive,
        }

        assert stored_content in payloads
