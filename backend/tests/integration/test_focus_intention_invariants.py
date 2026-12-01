from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import settings
from app.core.security import generate_session_token
from app.models import FocusSession, Intention

pytestmark = pytest.mark.integration

VERSION = "categories-provisional-v1"


async def create_user(client: httpx.AsyncClient) -> dict[str, str]:
    response = await client.post(
        "/api/v1/sessions/anonymous",
        json={
            "privacy_notice_acknowledged": True,
            "privacy_notice_version": settings.privacy_notice_version,
            "client_session_token": generate_session_token(),
        },
    )
    assert response.status_code == 201
    return {"Authorization": f"Bearer {response.json()['session_token']}"}


async def create_intention(
    client: httpx.AsyncClient,
    headers: dict[str, str],
    *,
    starts_in: int = -3600,
    ends_in: int | None = 3600,
    state: str = "planned",
) -> str:
    now = datetime.now(UTC)
    response = await client.post(
        "/api/v1/intentions",
        headers=headers,
        json={
            "category": "study",
            "category_taxonomy_version": VERSION,
            "starts_at": (now + timedelta(seconds=starts_in)).isoformat(),
            "ends_at": (
                (now + timedelta(seconds=ends_in)).isoformat() if ends_in is not None else None
            ),
        },
    )
    assert response.status_code == 201
    intention_id = response.json()["id"]

    if state != "planned":
        updated = await client.patch(
            f"/api/v1/intentions/{intention_id}",
            headers=headers,
            json={"status": state},
        )
        assert updated.status_code == 200

    return intention_id


def focus_payload(
    intention_id: str | None = None,
    *,
    category: str = "study",
    duration: int = 1200,
) -> dict[str, str | int]:
    payload: dict[str, str | int] = {
        "client_focus_id": str(uuid4()),
        "category": category,
        "category_taxonomy_version": VERSION,
        "planned_duration_seconds": duration,
    }

    if intention_id is not None:
        payload["intention_id"] = intention_id

    return payload


async def count_linked_focus(
    session_factory: async_sessionmaker[AsyncSession],
    intention_id: str,
) -> int:
    async with session_factory() as session:
        result = await session.scalar(
            select(func.count(FocusSession.id)).where(
                FocusSession.intention_id == UUID(intention_id)
            )
        )
        return result or 0


@pytest.mark.parametrize("ends_in", [3600, None])
async def test_planned_intention_accepts_matching_focus(
    client: httpx.AsyncClient,
    ends_in: int | None,
) -> None:
    headers = await create_user(client)
    intention_id = await create_intention(client, headers, ends_in=ends_in)

    response = await client.post(
        "/api/v1/focus-sessions",
        headers=headers,
        json=focus_payload(intention_id),
    )

    assert response.status_code == 201
    body = response.json()
    assert body["intention_id"] == intention_id
    assert body["category"] == "study"
    assert body["category_taxonomy_version"] == VERSION
    assert body["outcome"] == "active"


@pytest.mark.parametrize("state", ["cancelled", "completed"])
async def test_finalized_intention_rejects_new_focus(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    state: str,
) -> None:
    headers = await create_user(client)
    intention_id = await create_intention(client, headers, state=state)

    response = await client.post(
        "/api/v1/focus-sessions",
        headers=headers,
        json=focus_payload(intention_id),
    )

    assert response.status_code == 409
    assert response.json()["error"]["code"] == "conflict"
    assert await count_linked_focus(session_factory, intention_id) == 0


@pytest.mark.parametrize(
    ("starts_in", "ends_in"),
    [
        (3600, 7200),  # Todavía no comienza
        (-7200, -60),  # Ya terminó
        (-300, 300),  # No alcanza para 20 minutos
    ],
)
async def test_outside_interval_rejects_new_focus(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    starts_in: int,
    ends_in: int,
) -> None:
    headers = await create_user(client)
    intention_id = await create_intention(
        client,
        headers,
        starts_in=starts_in,
        ends_in=ends_in,
    )

    response = await client.post(
        "/api/v1/focus-sessions",
        headers=headers,
        json=focus_payload(intention_id),
    )

    assert response.status_code == 409
    assert await count_linked_focus(session_factory, intention_id) == 0


async def test_mismatched_category_is_rejected(
    client: httpx.AsyncClient,
) -> None:
    headers = await create_user(client)
    intention_id = await create_intention(client, headers)

    response = await client.post(
        "/api/v1/focus-sessions",
        headers=headers,
        json=focus_payload(
            intention_id,
            category="work",
        ),
    )

    assert response.status_code == 409
    assert response.json()["error"]["code"] == "conflict"


async def test_mismatched_taxonomy_is_rejected(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    headers = await create_user(client)
    intention_id = await create_intention(client, headers)

    # Simula una intención almacenada con taxonomía histórica.
    async with session_factory() as session:
        intention = await session.get(Intention, UUID(intention_id))
        assert intention is not None
        intention.category_taxonomy_version = "categories-previous-v0"
        await session.commit()

    response = await client.post(
        "/api/v1/focus-sessions",
        headers=headers,
        json=focus_payload(intention_id),
    )

    assert response.status_code == 409


async def test_foreign_and_missing_intentions_return_same_404(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    first_headers = await create_user(client)
    second_headers = await create_user(client)
    intention_id = await create_intention(client, first_headers)

    foreign = await client.post(
        "/api/v1/focus-sessions",
        headers=second_headers,
        json=focus_payload(intention_id),
    )
    missing = await client.post(
        "/api/v1/focus-sessions",
        headers=second_headers,
        json=focus_payload(str(uuid4())),
    )

    assert foreign.status_code == 404
    assert missing.status_code == 404
    assert foreign.json() == missing.json()
    assert await count_linked_focus(session_factory, intention_id) == 0


async def test_focus_without_intention_remains_allowed(
    client: httpx.AsyncClient,
) -> None:
    headers = await create_user(client)

    response = await client.post(
        "/api/v1/focus-sessions",
        headers=headers,
        json=focus_payload(),
    )

    assert response.status_code == 201
    assert response.json()["intention_id"] is None


async def test_existing_focus_can_finish_after_intention_cancelled(
    client: httpx.AsyncClient,
) -> None:
    headers = await create_user(client)
    intention_id = await create_intention(client, headers)

    created = await client.post(
        "/api/v1/focus-sessions",
        headers=headers,
        json=focus_payload(intention_id),
    )
    assert created.status_code == 201

    cancelled = await client.patch(
        f"/api/v1/intentions/{intention_id}",
        headers=headers,
        json={"status": "cancelled"},
    )
    assert cancelled.status_code == 200

    finished = await client.patch(
        f"/api/v1/focus-sessions/{created.json()['id']}/finish",
        headers=headers,
        json={"outcome": "completed"},
    )

    assert finished.status_code == 200
    assert finished.json()["outcome"] == "completed"
    assert finished.json()["intention_id"] == intention_id
