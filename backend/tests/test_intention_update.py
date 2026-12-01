from collections.abc import AsyncIterator
from datetime import UTC, datetime, timedelta
from unittest.mock import AsyncMock
from uuid import uuid4

import httpx
import pytest
from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from sqlalchemy.dialects import postgresql
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.dependencies import get_current_profile
from app.api.routes.intentions import router
from app.core.errors import AppError, app_error_handler, validation_error_handler
from app.db.session import get_db
from app.domain.enums import IntentionStatus
from app.domain.intention_limits import MAX_INTENTION_DURATION_SECONDS
from app.models import AnonymousProfile, Intention

START = datetime(2026, 10, 2, 12, tzinfo=UTC)
END = datetime(2026, 10, 2, 14, tzinfo=UTC)
VERSION = "categories-provisional-v1"


def intention_app(db: AsyncMock) -> FastAPI:
    test_app = FastAPI()
    test_app.include_router(router, prefix="/api/v1")
    test_app.add_exception_handler(AppError, app_error_handler)
    test_app.add_exception_handler(RequestValidationError, validation_error_handler)
    test_app.dependency_overrides[get_db] = lambda: db
    return test_app


@pytest.fixture
async def intention_client() -> AsyncIterator[tuple[httpx.AsyncClient, AsyncMock, Intention]]:
    profile = AnonymousProfile(id=uuid4())
    intention = Intention(
        id=uuid4(),
        profile_id=profile.id,
        category="study",
        category_taxonomy_version=VERSION,
        starts_at=START,
        ends_at=END,
        status=IntentionStatus.PLANNED,
        created_at=START,
        updated_at=START,
    )
    db = AsyncMock(spec=AsyncSession)
    db.scalar.return_value = intention
    test_app = intention_app(db)
    test_app.dependency_overrides[get_current_profile] = lambda: profile
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=test_app), base_url="http://test"
    ) as client:
        yield client, db, intention


async def test_update_own_intention_returns_public_response_and_commits(intention_client) -> None:
    client, db, intention = intention_client
    response = await client.patch(
        f"/api/v1/intentions/{intention.id}",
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
    assert body["id"] == str(intention.id)
    assert body["category"] == "work"
    assert body["category_taxonomy_version"] == VERSION
    assert datetime.fromisoformat(body["starts_at"]) == datetime(2026, 10, 2, 13, tzinfo=UTC)
    assert datetime.fromisoformat(body["ends_at"]) == datetime(2026, 10, 2, 15, tzinfo=UTC)
    assert body["status"] == "completed"
    assert datetime.fromisoformat(body["created_at"]) == START
    assert "profile_id" not in body
    db.commit.assert_awaited_once_with()
    db.refresh.assert_awaited_once_with(intention)
    statement = db.scalar.await_args.args[0]
    assert statement.compile().params == {
        "id_1": intention.id,
        "profile_id_1": intention.profile_id,
    }
    assert str(statement.compile(dialect=postgresql.dialect())).endswith("FOR UPDATE")
    assert statement.get_execution_options()["populate_existing"] is True


@pytest.mark.parametrize("payload", [{}, {"ends_at": "2026-10-02T15:00:00Z"}])
async def test_partial_update_preserves_omitted_fields(intention_client, payload) -> None:
    client, _, intention = intention_client
    response = await client.patch(f"/api/v1/intentions/{intention.id}", json=payload)

    assert response.status_code == 200
    body = response.json()
    assert body["category"] == "study"
    assert body["category_taxonomy_version"] == VERSION
    assert datetime.fromisoformat(body["starts_at"]) == START
    assert body["status"] == "planned"
    assert datetime.fromisoformat(body["created_at"]) == START
    expected_end = datetime.fromisoformat(payload["ends_at"]) if payload else END
    assert datetime.fromisoformat(body["ends_at"]) == expected_end


async def test_explicit_null_clears_only_optional_end(intention_client) -> None:
    client, db, intention = intention_client
    response = await client.patch(f"/api/v1/intentions/{intention.id}", json={"ends_at": None})

    assert response.status_code == 200
    assert response.json()["ends_at"] is None
    assert intention.starts_at == START
    db.commit.assert_awaited_once()


async def test_missing_or_unowned_intention_uses_same_404(intention_client) -> None:
    client, db, _ = intention_client
    db.scalar.return_value = None
    response = await client.patch(
        f"/api/v1/intentions/{uuid4()}", json={"ends_at": "2026-10-02T15:00:00Z"}
    )

    assert response.status_code == 404
    assert response.json() == {"error": {"code": "not_found", "message": "Intention was not found"}}
    db.commit.assert_not_awaited()
    db.refresh.assert_not_awaited()


@pytest.mark.parametrize("next_status", list(IntentionStatus))
async def test_planned_allows_data_changes_and_documented_transitions(
    intention_client, next_status: IntentionStatus
) -> None:
    client, db, intention = intention_client
    response = await client.patch(
        f"/api/v1/intentions/{intention.id}",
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
    assert response.json()["category"] == "work"
    assert response.json()["starts_at"] == "2026-10-02T13:00:00Z"
    assert response.json()["ends_at"] == "2026-10-02T15:00:00Z"
    assert intention.status == next_status
    db.commit.assert_awaited_once_with()
    db.refresh.assert_awaited_once_with(intention)


@pytest.mark.parametrize("current_status", [IntentionStatus.COMPLETED, IntentionStatus.CANCELLED])
@pytest.mark.parametrize(
    "payload",
    [
        {"status": "planned"},
        {"status": "completed"},
        {"status": "cancelled"},
        {"category": "work", "category_taxonomy_version": VERSION},
        {"category": "study", "category_taxonomy_version": VERSION},
        {"starts_at": "2026-10-02T13:00:00Z"},
        {"starts_at": "2026-10-02T15:00:00Z"},
        {"ends_at": "2026-10-02T15:00:00Z"},
        {"ends_at": None},
    ],
)
async def test_terminal_intention_rejects_nonempty_changes_without_mutation(
    intention_client, current_status: IntentionStatus, payload
) -> None:
    client, db, intention = intention_client
    intention.status = current_status
    response = await client.patch(f"/api/v1/intentions/{intention.id}", json=payload)

    assert response.status_code == 409
    assert response.json() == {
        "error": {"code": "conflict", "message": "A finalized intention cannot be modified"}
    }
    assert intention.status == current_status
    assert intention.category == "study"
    assert intention.category_taxonomy_version == VERSION
    assert intention.starts_at == START
    assert intention.ends_at == END
    assert intention.created_at == intention.updated_at == START
    db.commit.assert_not_awaited()
    db.refresh.assert_not_awaited()


@pytest.mark.parametrize("current_status", list(IntentionStatus))
async def test_empty_patch_is_valid_in_every_state_and_preserves_values(
    intention_client, current_status: IntentionStatus
) -> None:
    client, db, intention = intention_client
    intention.status = current_status
    response = await client.patch(f"/api/v1/intentions/{intention.id}", json={})

    assert response.status_code == 200
    assert response.json()["status"] == current_status
    assert intention.category == "study"
    assert intention.starts_at == START
    assert intention.ends_at == END
    assert intention.created_at == intention.updated_at == START
    db.commit.assert_awaited_once_with()
    db.refresh.assert_awaited_once_with(intention)


@pytest.mark.parametrize(
    "payload",
    [
        {"id": str(uuid4())},
        {"profile_id": str(uuid4())},
        {"created_at": "2026-10-02T13:00:00Z"},
        {"updated_at": "2026-10-02T13:00:00Z"},
        {"title": "private text"},
        {"category": None, "category_taxonomy_version": None},
        {"category": None, "category_taxonomy_version": VERSION},
        {"category": "study", "category_taxonomy_version": None},
        {"starts_at": None},
        {"status": None},
        {"category": "work"},
        {"category_taxonomy_version": VERSION},
        {"category": "invalid", "category_taxonomy_version": VERSION},
        {"category": "work", "category_taxonomy_version": "invalid"},
        {"status": "invalid"},
        {"starts_at": "not-a-date"},
        {"starts_at": "2026-10-02T12:00:00"},
        {"ends_at": "2026-10-02T14:00:00"},
        {"starts_at": "2026-10-02T14:00:00Z", "ends_at": "2026-10-02T14:00:00Z"},
        {"starts_at": "2026-10-02T15:00:00Z", "ends_at": "2026-10-02T14:00:00Z"},
    ],
)
async def test_invalid_payload_is_rejected_before_mutation(intention_client, payload) -> None:
    client, db, intention = intention_client
    response = await client.patch(f"/api/v1/intentions/{intention.id}", json=payload)

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    assert intention.category == "study"
    assert intention.starts_at == START
    assert intention.ends_at == END
    assert intention.status == IntentionStatus.PLANNED
    db.scalar.assert_not_awaited()
    db.commit.assert_not_awaited()


@pytest.mark.parametrize(
    "payload",
    [
        {"starts_at": "2026-10-02T14:00:00Z"},
        {"starts_at": "2026-10-02T15:00:00Z"},
        {"ends_at": "2026-10-02T12:00:00Z"},
        {"ends_at": "2026-10-02T11:00:00Z"},
    ],
)
async def test_partial_dates_are_validated_against_stored_dates(intention_client, payload) -> None:
    client, db, intention = intention_client
    payload = {**payload, "category": "work", "category_taxonomy_version": VERSION}
    response = await client.patch(f"/api/v1/intentions/{intention.id}", json=payload)

    assert response.status_code == 422
    assert response.json() == {
        "error": {
            "code": "validation_error",
            "message": "ends_at must be later than starts_at",
        }
    }
    assert intention.category == "study"
    assert intention.starts_at == START
    assert intention.ends_at == END
    db.commit.assert_not_awaited()
    db.refresh.assert_not_awaited()


@pytest.mark.parametrize("token", [None, "invalid-session"])
async def test_patch_requires_anonymous_authentication(token: str | None) -> None:
    db = AsyncMock(spec=AsyncSession)
    db.scalar.return_value = None
    test_app = intention_app(db)
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=test_app), base_url="http://test"
    ) as client:
        response = await client.patch(
            f"/api/v1/intentions/{uuid4()}", headers=headers, json={"ends_at": None}
        )

    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    assert response.json()["error"]["code"] == "unauthorized"
    db.commit.assert_not_awaited()


@pytest.mark.parametrize(
    ("seconds", "expected_status"),
    [
        (1, 200),
        (MAX_INTENTION_DURATION_SECONDS, 200),
        (MAX_INTENTION_DURATION_SECONDS + 1, 422),
    ],
)
@pytest.mark.parametrize(
    "change",
    ["ends_only", "starts_only", "both"],
)
async def test_intention_duration_limits_on_update(
    intention_client,
    seconds,
    expected_status,
    change,
) -> None:
    client, db, intention = intention_client

    if change == "ends_only":
        payload = {
            "ends_at": (START + timedelta(seconds=seconds)).isoformat(),
        }
    elif change == "starts_only":
        payload = {
            "starts_at": (END - timedelta(seconds=seconds)).isoformat(),
        }
    else:
        payload = {
            "starts_at": START.isoformat(),
            "ends_at": (START + timedelta(seconds=seconds)).isoformat(),
        }

    response = await client.patch(
        f"/api/v1/intentions/{intention.id}",
        json=payload,
    )

    assert response.status_code == expected_status

    if expected_status == 422:
        assert response.json()["error"]["code"] == "validation_error"
        assert intention.starts_at == START
        assert intention.ends_at == END

        db.commit.assert_not_awaited()
        db.refresh.assert_not_awaited()
    else:
        db.commit.assert_awaited_once()
        db.refresh.assert_awaited_once_with(intention)
