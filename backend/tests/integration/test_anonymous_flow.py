from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import settings
from app.core.security import generate_session_token, hash_session_token
from app.domain.enums import ConsentType
from app.models import (
    AnonymousProfile,
    AnonymousSession,
    ConsentEvent,
    DeletionReceipt,
    FocusSession,
    Intention,
    Intervention,
    InterventionFeedback,
    InterventionPreference,
    InterventionResponseEvent,
    UsageMetric,
)
from app.services.consents import current_notice_version

pytestmark = pytest.mark.integration
TAXONOMY_VERSION = "categories-provisional-v1"


async def create_session(client: httpx.AsyncClient) -> tuple[str, str]:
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
    return body["profile_id"], body["session_token"]


def authorization(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


async def set_consent(
    client: httpx.AsyncClient,
    token: str,
    consent_type: str,
    action: str,
) -> httpx.Response:
    return await client.post(
        "/api/v1/privacy/consent-events",
        headers=authorization(token),
        json={
            "consent_type": consent_type,
            "action": action,
            "notice_version": current_notice_version(ConsentType(consent_type)),
        },
    )


async def create_intention(
    client: httpx.AsyncClient, token: str, category: str = "study"
) -> dict[str, object]:
    now = datetime.now(UTC)
    response = await client.post(
        "/api/v1/intentions",
        headers=authorization(token),
        json={
            "category": category,
            "category_taxonomy_version": TAXONOMY_VERSION,
            "starts_at": (now - timedelta(hours=1)).isoformat(),
            "ends_at": (now + timedelta(hours=1)).isoformat(),
        },
    )
    assert response.status_code == 201
    return response.json()


def metric_payload(
    *,
    client_metric_id: UUID | None = None,
    intention_id: str | None = None,
    observed_category: str = "social",
) -> dict[str, object]:
    now = datetime.now(UTC)
    payload: dict[str, object] = {
        "client_metric_id": str(client_metric_id or uuid4()),
        "observed_category": observed_category,
        "category_taxonomy_version": TAXONOMY_VERSION,
        "window_start": (now - timedelta(minutes=20)).isoformat(),
        "window_end": now.isoformat(),
        "observed_duration_seconds": 600,
        "opening_count": 4,
    }
    if intention_id is not None:
        payload["intention_id"] = intention_id
    return payload


async def test_tokens_are_hashed_and_intentions_are_isolated(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    _, first_token = await create_session(client)
    _, second_token = await create_session(client)
    intention = await create_intention(client, first_token)

    forbidden = await client.get(
        f"/api/v1/intentions/{intention['id']}", headers=authorization(second_token)
    )
    assert forbidden.status_code == 404

    async with session_factory() as session:
        stored = await session.scalar(
            select(AnonymousSession).where(
                AnonymousSession.token_hash == hash_session_token(first_token)
            )
        )
        assert stored is not None
        assert stored.token_hash != first_token


async def test_usage_consent_controls_processing_and_revocation(
    client: httpx.AsyncClient,
) -> None:
    _, token = await create_session(client)
    headers = authorization(token)

    rejected = await client.post("/api/v1/usage-metrics", headers=headers, json=metric_payload())
    assert rejected.status_code == 403
    assert (await client.get("/api/v1/usage-metrics", headers=headers)).json() == []

    granted = await set_consent(client, token, "usage_metrics_processing", "granted")
    assert granted.status_code == 201
    accepted = await client.post("/api/v1/usage-metrics", headers=headers, json=metric_payload())
    assert accepted.status_code == 201
    assert accepted.json()["metric"]["detection_reason"] == "insufficient_context"
    assert accepted.json()["intervention"] is None

    revoked = await set_consent(client, token, "usage_metrics_processing", "revoked")
    assert revoked.status_code == 201
    rejected_after_revoke = await client.post(
        "/api/v1/usage-metrics", headers=headers, json=metric_payload()
    )
    assert rejected_after_revoke.status_code == 403
    stored = await client.get("/api/v1/usage-metrics", headers=headers)
    assert len(stored.json()) == 1


async def test_training_consent_is_independent_and_isolated(
    client: httpx.AsyncClient,
) -> None:
    _, training_token = await create_session(client)
    _, usage_token = await create_session(client)

    assert (
        await set_consent(client, training_token, "model_training", "granted")
    ).status_code == 201
    assert (
        await set_consent(client, usage_token, "usage_metrics_processing", "granted")
    ).status_code == 201

    training_states = (
        await client.get("/api/v1/privacy/consents", headers=authorization(training_token))
    ).json()
    usage_states = (
        await client.get("/api/v1/privacy/consents", headers=authorization(usage_token))
    ).json()
    training_map = {item["consent_type"]: item["is_active"] for item in training_states}
    usage_map = {item["consent_type"]: item["is_active"] for item in usage_states}

    assert training_map["model_training"] is True
    assert training_map["usage_metrics_processing"] is False
    assert usage_map["model_training"] is False
    assert usage_map["usage_metrics_processing"] is True
    rejected = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(training_token),
        json=metric_payload(),
    )
    assert rejected.status_code == 403


async def test_foreign_detection_context_is_rejected(client: httpx.AsyncClient) -> None:
    _, owner_token = await create_session(client)
    _, other_token = await create_session(client)
    intention = await create_intention(client, owner_token)
    assert (
        await set_consent(client, other_token, "usage_metrics_processing", "granted")
    ).status_code == 201

    response = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(other_token),
        json=metric_payload(intention_id=str(intention["id"])),
    )

    assert response.status_code == 404


async def test_metric_idempotency_conflict_and_profile_isolation(
    client: httpx.AsyncClient,
) -> None:
    _, first_token = await create_session(client)
    _, second_token = await create_session(client)
    for token in (first_token, second_token):
        assert (
            await set_consent(client, token, "usage_metrics_processing", "granted")
        ).status_code == 201
    intention = await create_intention(client, first_token)
    client_metric_id = uuid4()
    payload = metric_payload(client_metric_id=client_metric_id, intention_id=str(intention["id"]))

    created = await client.post(
        "/api/v1/usage-metrics", headers=authorization(first_token), json=payload
    )
    replayed = await client.post(
        "/api/v1/usage-metrics", headers=authorization(first_token), json=payload
    )
    assert created.status_code == 201
    assert replayed.status_code == 200
    assert replayed.json()["replayed"] is True
    assert replayed.json()["metric"]["id"] == created.json()["metric"]["id"]
    assert replayed.json()["intervention"]["id"] == created.json()["intervention"]["id"]

    changed_payload = dict(payload)
    changed_payload["observed_duration_seconds"] = 500
    conflict = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(first_token),
        json=changed_payload,
    )
    assert conflict.status_code == 409

    isolated_payload = metric_payload(client_metric_id=client_metric_id)
    isolated = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(second_token),
        json=isolated_payload,
    )
    assert isolated.status_code == 201


async def test_postponement_history_and_final_state(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    _, token = await create_session(client)
    headers = authorization(token)
    assert (
        await set_consent(client, token, "usage_metrics_processing", "granted")
    ).status_code == 201
    intention = await create_intention(client, token)
    metric = await client.post(
        "/api/v1/usage-metrics",
        headers=headers,
        json=metric_payload(intention_id=str(intention["id"])),
    )
    intervention_id = metric.json()["intervention"]["id"]
    postponed_until = datetime.now(UTC) + timedelta(minutes=10)
    postponed = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=headers,
        json={
            "client_response_id": str(uuid4()),
            "action": "postponed",
            "postponed_until": postponed_until.isoformat(),
        },
    )
    assert postponed.status_code == 200

    too_soon = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=headers,
        json={
            "client_response_id": str(uuid4()),
            "action": "accepted",
        },
    )
    assert too_soon.status_code == 409

    async with session_factory() as session:
        stored = await session.get(Intervention, UUID(intervention_id))
        assert stored is not None
        stored.postponed_until = datetime.now(UTC) - timedelta(seconds=1)
        await session.commit()

    accepted = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=headers,
        json={
            "client_response_id": str(uuid4()),
            "action": "accepted",
        },
    )
    assert accepted.status_code == 200
    finalized = await client.post(
        f"/api/v1/interventions/{intervention_id}/responses",
        headers=headers,
        json={
            "client_response_id": str(uuid4()),
            "action": "rejected",
        },
    )
    assert finalized.status_code == 409
    history = await client.get(
        f"/api/v1/interventions/{intervention_id}/responses", headers=headers
    )
    assert [item["action"] for item in history.json()] == ["postponed", "accepted"]


async def test_resource_isolation_and_cascade_deletion(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    profile_id, owner_token = await create_session(client)
    _, other_token = await create_session(client)
    owner_headers = authorization(owner_token)
    other_headers = authorization(other_token)
    assert (
        await set_consent(client, owner_token, "usage_metrics_processing", "granted")
    ).status_code == 201
    intention = await create_intention(client, owner_token)
    focus = await client.post(
        "/api/v1/focus-sessions",
        headers=owner_headers,
        json={
            "client_focus_id": str(uuid4()),
            "intention_id": intention["id"],
            "category": "study",
            "category_taxonomy_version": TAXONOMY_VERSION,
            "planned_duration_seconds": 1_200,
        },
    )
    assert focus.status_code == 201
    metric = await client.post(
        "/api/v1/usage-metrics",
        headers=owner_headers,
        json=metric_payload(intention_id=str(intention["id"])),
    )
    intervention_id = metric.json()["intervention"]["id"]
    assert (
        await client.put(
            "/api/v1/profiles/me/improvement-areas",
            headers=owner_headers,
            json={"improvement_areas": ["focus"]},
        )
    ).status_code == 200
    assert (
        await client.put(
            "/api/v1/profiles/me/intervention-preferences",
            headers=owner_headers,
            json={"time_zone": "UTC", "max_per_24_hours": 1},
        )
    ).status_code == 200
    assert (
        await client.post(
            f"/api/v1/interventions/{intervention_id}/responses",
            headers=owner_headers,
            json={
                "client_response_id": str(uuid4()),
                "action": "intentional_use",
            },
        )
    ).status_code == 200
    assert (
        await client.put(
            f"/api/v1/interventions/{intervention_id}/feedback",
            headers=owner_headers,
            json={"rating": "incorrect", "false_positive": True},
        )
    ).status_code == 200

    assert (
        await client.patch(
            f"/api/v1/focus-sessions/{focus.json()['id']}/finish",
            headers=other_headers,
            json={"outcome": "completed"},
        )
    ).status_code == 404
    assert (
        await client.get(
            f"/api/v1/interventions/{intervention_id}/responses",
            headers=other_headers,
        )
    ).status_code == 404
    assert (
        await client.put(
            f"/api/v1/interventions/{intervention_id}/feedback",
            headers=other_headers,
            json={"rating": "useful", "false_positive": False},
        )
    ).status_code == 404
    assert (await client.get("/api/v1/usage-metrics", headers=other_headers)).json() == []
    assert (await client.get("/api/v1/interventions", headers=other_headers)).json() == []
    other_profile = await client.get("/api/v1/profiles/me", headers=other_headers)
    assert other_profile.json()["improvement_areas"] == []
    other_preferences = await client.get(
        "/api/v1/profiles/me/intervention-preferences", headers=other_headers
    )
    assert other_preferences.json()["max_per_24_hours"] == 4
    owner_summary = await client.get("/api/v1/summaries/weekly", headers=owner_headers)
    other_summary = await client.get("/api/v1/summaries/weekly", headers=other_headers)
    assert owner_summary.json()["observed_usage_seconds"] == 600
    assert other_summary.json()["observed_usage_seconds"] == 0
    assert (await client.get("/api/v1/exercises", headers=other_headers)).status_code == 200
    assert (await client.get("/api/v1/exercises")).status_code == 401

    deletion = await client.delete("/api/v1/profiles/me", headers=owner_headers)
    assert deletion.status_code == 200
    assert (await client.get("/api/v1/sessions/me", headers=owner_headers)).status_code == 401

    profile_uuid = UUID(profile_id)
    owned_models = (
        AnonymousSession,
        ConsentEvent,
        FocusSession,
        Intention,
        Intervention,
        InterventionFeedback,
        InterventionPreference,
        InterventionResponseEvent,
        UsageMetric,
    )
    async with session_factory() as session:
        profile_count = await session.scalar(
            select(func.count(AnonymousProfile.id)).where(AnonymousProfile.id == profile_uuid)
        )
        assert profile_count == 0
        for model in owned_models:
            count = await session.scalar(
                select(func.count()).select_from(model).where(model.profile_id == profile_uuid)
            )
            assert count == 0
        receipt = await session.get(DeletionReceipt, UUID(deletion.json()["receipt_id"]))
        assert receipt is not None
