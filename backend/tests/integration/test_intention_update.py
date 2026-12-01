from datetime import UTC, datetime
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import settings
from app.core.errors import ConflictError
from app.core.security import generate_session_token
from app.domain.enums import IntentionStatus
from app.models import Intention
from app.schemas.mvp import IntentionRead, IntentionUpdate
from app.services.intentions import update_owned_intention

pytestmark = pytest.mark.integration
VERSION = "categories-provisional-v1"
START = "2026-10-02T12:00:00Z"
END = "2026-10-02T14:00:00Z"


async def anonymous_session(client: httpx.AsyncClient) -> tuple[str, str]:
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


@pytest.fixture
async def owned_intention(client: httpx.AsyncClient) -> tuple[str, str, dict[str, object]]:
    profile_id, token = await anonymous_session(client)
    response = await client.post(
        "/api/v1/intentions",
        headers=authorization(token),
        json={
            "category": "study",
            "category_taxonomy_version": VERSION,
            "starts_at": START,
            "ends_at": END,
        },
    )
    assert response.status_code == 201
    return profile_id, token, response.json()


async def test_update_persists_in_postgresql_and_keeps_public_contract(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    owned_intention,
) -> None:
    profile_id, token, original = owned_intention
    url = f"/api/v1/intentions/{original['id']}"
    response = await client.patch(
        url,
        headers=authorization(token),
        json={
            "category": "work",
            "category_taxonomy_version": VERSION,
            "starts_at": "2026-10-02T10:00:00-03:00",
            "ends_at": "2026-10-02T12:00:00-03:00",
            "status": "completed",
        },
    )

    assert response.status_code == 200
    body = response.json()
    assert body["id"] == original["id"]
    assert body["created_at"] == original["created_at"]
    assert body["category"] == "work"
    assert body["category_taxonomy_version"] == VERSION
    assert body["status"] == "completed"
    assert "profile_id" not in body
    assert datetime.fromisoformat(body["updated_at"]) >= datetime.fromisoformat(
        original["updated_at"]
    )
    async with session_factory() as session:
        stored = await session.get(Intention, UUID(original["id"]))
        assert stored is not None
        assert stored.profile_id == UUID(profile_id)
        assert stored.category == "work"
        assert stored.category_taxonomy_version == VERSION
        assert stored.status == "completed"
        assert stored.starts_at == datetime(2026, 10, 2, 13, tzinfo=UTC)
        assert stored.ends_at == datetime(2026, 10, 2, 15, tzinfo=UTC)
        assert stored.created_at == datetime.fromisoformat(original["created_at"])
        assert stored.updated_at == datetime.fromisoformat(body["updated_at"])
    retrieved = await client.get(url, headers=authorization(token))
    assert retrieved.status_code == 200
    assert retrieved.json() == body


@pytest.mark.parametrize("payload", [{}, {"ends_at": "2026-10-02T15:00:00Z"}, {"ends_at": None}])
async def test_partial_update_preserves_omitted_values_in_postgresql(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    owned_intention,
    payload,
) -> None:
    _, token, original = owned_intention
    response = await client.patch(
        f"/api/v1/intentions/{original['id']}", headers=authorization(token), json=payload
    )

    assert response.status_code == 200
    body = response.json()
    for field in (
        "id",
        "category",
        "category_taxonomy_version",
        "starts_at",
        "status",
        "created_at",
    ):
        assert body[field] == original[field]
    expected_end = payload.get("ends_at", original["ends_at"])
    async with session_factory() as session:
        stored = await session.get(Intention, UUID(original["id"]))
        assert stored is not None
        assert stored.category == original["category"]
        assert stored.starts_at == datetime.fromisoformat(original["starts_at"])
        assert stored.status == original["status"]
        assert stored.ends_at == (
            datetime.fromisoformat(expected_end) if expected_end is not None else None
        )
    assert body["ends_at"] == (
        datetime.fromisoformat(expected_end).isoformat().replace("+00:00", "Z")
        if expected_end is not None
        else None
    )


async def test_other_profile_and_missing_intention_return_identical_404_and_preserve_isolation(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    owned_intention,
) -> None:
    profile_id, owner_token, original = owned_intention
    _, other_token = await anonymous_session(client)
    forbidden = await client.patch(
        f"/api/v1/intentions/{original['id']}",
        headers=authorization(other_token),
        json={"ends_at": None},
    )
    missing = await client.patch(
        f"/api/v1/intentions/{uuid4()}",
        headers=authorization(owner_token),
        json={"ends_at": None},
    )

    assert forbidden.status_code == missing.status_code == 404
    assert (
        forbidden.json()
        == missing.json()
        == {"error": {"code": "not_found", "message": "Intention was not found"}}
    )
    owner_view = await client.get(
        f"/api/v1/intentions/{original['id']}", headers=authorization(owner_token)
    )
    assert owner_view.status_code == 200
    assert owner_view.json() == original
    other_view = await client.get("/api/v1/intentions", headers=authorization(other_token))
    assert other_view.status_code == 200
    assert other_view.json() == []
    async with session_factory() as session:
        stored = await session.get(Intention, UUID(original["id"]))
        assert stored is not None
        assert stored.profile_id == UUID(profile_id)
        assert stored.ends_at == datetime.fromisoformat(END)


@pytest.mark.parametrize(
    "payload",
    [
        {"id": str(uuid4())},
        {"profile_id": str(uuid4())},
        {"created_at": START},
        {"updated_at": END},
        {"starts_at": None},
        {"status": None},
        {"category": None, "category_taxonomy_version": None},
        {"category": "invalid", "category_taxonomy_version": VERSION},
        {"category": "work"},
        {"ends_at": "2026-10-02T14:00:00"},
        {"starts_at": "2026-10-02T14:00:00Z"},
        {"ends_at": "2026-10-02T11:00:00Z"},
    ],
)
async def test_rejected_update_does_not_change_postgresql_data(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    owned_intention,
    payload,
) -> None:
    profile_id, token, original = owned_intention
    response = await client.patch(
        f"/api/v1/intentions/{original['id']}", headers=authorization(token), json=payload
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    async with session_factory() as session:
        stored = await session.get(Intention, UUID(original["id"]))
        assert stored is not None
        assert stored.profile_id == UUID(profile_id)
        assert stored.category == original["category"]
        assert stored.starts_at == datetime.fromisoformat(START)
        assert stored.ends_at == datetime.fromisoformat(END)
        assert stored.status == original["status"]
        assert stored.created_at == datetime.fromisoformat(original["created_at"])
        assert stored.updated_at == datetime.fromisoformat(original["updated_at"])


@pytest.mark.parametrize("next_status", list(IntentionStatus))
async def test_planned_updates_and_transitions_are_persisted(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    owned_intention,
    next_status: IntentionStatus,
) -> None:
    _, token, original = owned_intention
    response = await client.patch(
        f"/api/v1/intentions/{original['id']}",
        headers=authorization(token),
        json={
            "category": "work",
            "category_taxonomy_version": VERSION,
            "starts_at": "2026-10-02T13:00:00Z",
            "ends_at": "2026-10-02T15:00:00Z",
            "status": next_status,
        },
    )

    assert response.status_code == 200
    assert response.json()["status"] == next_status
    async with session_factory() as session:
        stored = await session.get(Intention, UUID(original["id"]))
        assert stored is not None
        assert IntentionRead.model_validate(stored).model_dump(mode="json") == response.json()
        assert stored.category == "work"
        assert stored.status == next_status
        assert stored.starts_at == datetime(2026, 10, 2, 13, tzinfo=UTC)
        assert stored.ends_at == datetime(2026, 10, 2, 15, tzinfo=UTC)


@pytest.mark.parametrize("current_status", [IntentionStatus.COMPLETED, IntentionStatus.CANCELLED])
@pytest.mark.parametrize(
    "payload",
    [
        {"status": "planned"},
        {"status": "completed"},
        {"status": "cancelled"},
        {"category": "work", "category_taxonomy_version": VERSION},
        {"starts_at": "2026-10-02T13:00:00Z"},
        {"ends_at": "2026-10-02T15:00:00Z"},
        {"ends_at": None},
    ],
)
async def test_terminal_conflict_does_not_modify_postgresql_data(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    owned_intention,
    current_status: IntentionStatus,
    payload,
) -> None:
    _, token, original = owned_intention
    url = f"/api/v1/intentions/{original['id']}"
    finalized = await client.patch(
        url, headers=authorization(token), json={"status": current_status}
    )
    assert finalized.status_code == 200
    response = await client.patch(url, headers=authorization(token), json=payload)

    assert response.status_code == 409
    assert response.json() == {
        "error": {"code": "conflict", "message": "A finalized intention cannot be modified"}
    }
    async with session_factory() as session:
        stored = await session.get(Intention, UUID(original["id"]))
        assert stored is not None
        assert IntentionRead.model_validate(stored).model_dump(mode="json") == finalized.json()
    retrieved = await client.get(url, headers=authorization(token))
    assert retrieved.status_code == 200
    assert retrieved.json() == finalized.json()


@pytest.mark.parametrize("current_status", list(IntentionStatus))
async def test_empty_patch_preserves_postgresql_data_and_timestamps_in_every_state(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    owned_intention,
    current_status: IntentionStatus,
) -> None:
    _, token, original = owned_intention
    url = f"/api/v1/intentions/{original['id']}"
    state_response = await client.patch(
        url, headers=authorization(token), json={"status": current_status}
    )
    assert state_response.status_code == 200
    response = await client.patch(url, headers=authorization(token), json={})

    assert response.status_code == 200
    assert response.json() == state_response.json()
    async with session_factory() as session:
        stored = await session.get(Intention, UUID(original["id"]))
        assert stored is not None
        assert IntentionRead.model_validate(stored).model_dump(mode="json") == state_response.json()


@pytest.mark.parametrize("terminal_status", [IntentionStatus.COMPLETED, IntentionStatus.CANCELLED])
async def test_locked_update_reloads_cached_state_before_validation(
    session_factory: async_sessionmaker[AsyncSession],
    owned_intention,
    terminal_status: IntentionStatus,
) -> None:
    profile_id, _, original = owned_intention
    intention_id = UUID(original["id"])
    async with session_factory() as first_session:
        cached = await first_session.get(Intention, intention_id)
        assert cached is not None
        assert cached.status == IntentionStatus.PLANNED
        async with session_factory() as second_session:
            await update_owned_intention(
                second_session,
                UUID(profile_id),
                intention_id,
                IntentionUpdate(status=terminal_status),
            )
        with pytest.raises(ConflictError, match="A finalized intention cannot be modified"):
            await update_owned_intention(
                first_session,
                UUID(profile_id),
                intention_id,
                IntentionUpdate.model_validate(
                    {"category": "work", "category_taxonomy_version": VERSION}
                ),
            )
        assert cached.status == terminal_status
        assert cached.category == "study"
    async with session_factory() as session:
        stored = await session.get(Intention, intention_id)
        assert stored is not None
        assert stored.status == terminal_status
        assert stored.category == "study"
