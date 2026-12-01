import asyncio
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import settings
from app.core.security import generate_session_token
from app.main import app
from app.models import FocusSession

pytestmark = pytest.mark.integration

VERSION = "categories-provisional-v1"
PATH = "/api/v1/focus-sessions"


def assert_same_running_session(current: dict, original: dict) -> None:
    # The open work interval advances with server time; identity and state do not.
    current = current.copy()
    original = original.copy()
    assert current.pop("effective_duration_seconds") >= 0
    assert original.pop("effective_duration_seconds") >= 0
    assert current == original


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


def focus_payload(client_focus_id: UUID) -> dict[str, object]:
    return {
        "client_focus_id": str(client_focus_id),
        "category": "study",
        "category_taxonomy_version": VERSION,
        "planned_duration_seconds": 1200,
    }


async def count_focus(
    factory: async_sessionmaker[AsyncSession],
    keys: UUID | list[UUID],
) -> int:
    selected = [keys] if isinstance(keys, UUID) else keys

    async with factory() as db:
        return (
            await db.scalar(
                select(func.count(FocusSession.id)).where(
                    FocusSession.client_focus_id.in_(selected)
                )
            )
            or 0
        )


async def test_identical_retry_returns_same_session(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    headers = await create_user(client)
    key = uuid4()

    first = await client.post(PATH, headers=headers, json=focus_payload(key))
    retry = await client.post(PATH, headers=headers, json=focus_payload(key))

    assert first.status_code == 201
    assert retry.status_code == 200
    assert_same_running_session(retry.json(), first.json())
    assert await count_focus(session_factory, key) == 1


async def test_changed_payload_with_same_key_returns_409(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    headers = await create_user(client)
    key = uuid4()

    first = await client.post(PATH, headers=headers, json=focus_payload(key))
    assert first.status_code == 201

    changed = {
        **focus_payload(key),
        "planned_duration_seconds": 1800,
    }
    retry = await client.post(PATH, headers=headers, json=changed)

    assert retry.status_code == 409
    assert retry.json()["error"]["code"] == "conflict"
    assert await count_focus(session_factory, key) == 1


async def test_second_active_focus_is_rejected(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    headers = await create_user(client)

    first_key = uuid4()
    second_key = uuid4()

    first = await client.post(PATH, headers=headers, json=focus_payload(first_key))
    second = await client.post(PATH, headers=headers, json=focus_payload(second_key))

    assert first.status_code == 201
    assert second.status_code == 409
    assert await count_focus(session_factory, [first_key, second_key]) == 1


async def test_new_focus_allowed_after_finish_and_old_replay_works(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    headers = await create_user(client)
    old_key = uuid4()

    first = await client.post(PATH, headers=headers, json=focus_payload(old_key))
    assert first.status_code == 201

    finished = await client.patch(
        f"{PATH}/{first.json()['id']}/finish",
        headers=headers,
        json={"outcome": "completed"},
    )
    assert finished.status_code == 200

    old_replay = await client.post(PATH, headers=headers, json=focus_payload(old_key))
    assert old_replay.status_code == 200
    assert old_replay.json()["id"] == first.json()["id"]
    assert old_replay.json()["outcome"] == "completed"

    new_key = uuid4()

    second = await client.post(PATH, headers=headers, json=focus_payload(new_key))
    assert second.status_code == 201
    assert second.json()["id"] != first.json()["id"]

    assert await count_focus(session_factory, [old_key, new_key]) == 2


async def test_recover_after_client_restart(
    client: httpx.AsyncClient,
) -> None:
    headers = await create_user(client)
    key = uuid4()

    created = await client.post(PATH, headers=headers, json=focus_payload(key))
    assert created.status_code == 201

    # Nueva instancia HTTP: simula reiniciar el cliente móvil.
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app),
        base_url="http://test",
    ) as restarted_client:
        recovered = await restarted_client.get(
            f"{PATH}/active",
            headers=headers,
        )
        retry = await restarted_client.post(
            PATH,
            headers=headers,
            json=focus_payload(key),
        )

    assert recovered.status_code == 200
    assert_same_running_session(recovered.json(), created.json())
    assert retry.status_code == 200
    assert_same_running_session(retry.json(), created.json())


async def test_active_lookup_returns_404_without_active_session(
    client: httpx.AsyncClient,
) -> None:
    headers = await create_user(client)

    response = await client.get(
        f"{PATH}/active",
        headers=headers,
    )

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "not_found"


async def test_same_client_key_is_scoped_by_profile(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    first_headers = await create_user(client)
    second_headers = await create_user(client)
    key = uuid4()

    first = await client.post(PATH, headers=first_headers, json=focus_payload(key))
    second = await client.post(PATH, headers=second_headers, json=focus_payload(key))

    assert first.status_code == 201
    assert second.status_code == 201
    assert first.json()["id"] != second.json()["id"]
    assert await count_focus(session_factory, key) == 2

    first_active = await client.get(f"{PATH}/active", headers=first_headers)
    second_active = await client.get(f"{PATH}/active", headers=second_headers)

    assert first_active.json()["id"] == first.json()["id"]
    assert second_active.json()["id"] == second.json()["id"]


async def test_concurrent_identical_starts_create_one_session(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    headers = await create_user(client)

    key = uuid4()
    payload = focus_payload(key)

    responses = await asyncio.gather(
        client.post(PATH, headers=headers, json=payload),
        client.post(PATH, headers=headers, json=payload),
    )

    assert sorted(r.status_code for r in responses) == [200, 201]
    assert_same_running_session(responses[0].json(), responses[1].json())
    assert await count_focus(session_factory, key) == 1


async def test_concurrent_different_starts_allow_only_one_active(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    headers = await create_user(client)

    first_key = uuid4()
    second_key = uuid4()

    responses = await asyncio.gather(
        client.post(
            PATH,
            headers=headers,
            json=focus_payload(first_key),
        ),
        client.post(
            PATH,
            headers=headers,
            json=focus_payload(second_key),
        ),
    )

    assert sorted(r.status_code for r in responses) == [201, 409]

    assert await count_focus(session_factory, [first_key, second_key]) == 1


async def test_missing_client_focus_id_is_rejected(
    client: httpx.AsyncClient,
) -> None:
    headers = await create_user(client)
    payload = focus_payload(uuid4())
    del payload["client_focus_id"]

    response = await client.post(PATH, headers=headers, json=payload)

    assert response.status_code == 422
