import asyncio
import logging
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import AsyncMock
from uuid import UUID

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy import create_engine, func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import Session

from app.api.routes.profiles import router as profiles_router
from app.api.routes.sessions import router as sessions_router
from app.core.config import settings
from app.core.errors import (
    AppError,
    AuthenticationError,
    app_error_handler,
    integrity_error_handler,
    unhandled_exception_handler,
)
from app.core.logging import SafeRequestLoggingMiddleware
from app.core.security import generate_session_token, hash_session_token
from app.db.base import Base
from app.db.session import get_db
from app.models import (
    AnonymousProfile,
    AnonymousSession,
    ConsentEvent,
    Intention,
    InterventionPreference,
)
from app.services import sessions


def authorization(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture
async def session_client():
    engine = create_engine("sqlite://")
    Base.metadata.create_all(engine)
    with Session(engine, expire_on_commit=False) as store:
        db = AsyncMock(spec=AsyncSession)
        for method in ("add", "scalar", "flush", "commit", "rollback", "refresh"):
            getattr(db, method).side_effect = getattr(store, method)
        test_app = FastAPI()
        test_app.include_router(sessions_router, prefix="/api/v1")
        test_app.include_router(profiles_router, prefix="/api/v1")
        test_app.add_middleware(SafeRequestLoggingMiddleware)
        test_app.add_exception_handler(AppError, app_error_handler)
        test_app.add_exception_handler(IntegrityError, integrity_error_handler)
        test_app.add_exception_handler(Exception, unhandled_exception_handler)
        test_app.dependency_overrides[get_db] = lambda: db
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=test_app, raise_app_exceptions=False),
            base_url="http://test",
        ) as client:
            created = await client.post(
                "/api/v1/sessions/anonymous",
                json={
                    "privacy_notice_acknowledged": True,
                    "privacy_notice_version": settings.privacy_notice_version,
                    "client_session_token": generate_session_token(),
                },
            )
            assert created.status_code == 201
            token = created.json()["session_token"]
            session_id = store.scalar(
                select(AnonymousSession.id).where(
                    AnonymousSession.token_hash == hash_session_token(token)
                )
            )
            db.reset_mock()
            yield SimpleNamespace(
                client=client,
                db=db,
                store=store,
                token=token,
                session_id=session_id,
                profile_id=UUID(created.json()["profile_id"]),
            )
    engine.dispose()


def data_counts(store):
    return {
        model.__tablename__: store.scalar(select(func.count()).select_from(model))
        for model in (AnonymousProfile, ConsentEvent, InterventionPreference, Intention)
    }


async def test_rotation_keeps_profile_and_returns_only_a_committed_hashed_token(
    session_client, caplog
) -> None:
    h = session_client
    caplog.set_level(logging.INFO)
    other_token = generate_session_token()
    other_session = AnonymousSession(
        profile_id=h.profile_id, token_hash=hash_session_token(other_token)
    )
    h.store.add(other_session)
    h.store.commit()
    original = await h.client.get("/api/v1/sessions/me", headers=authorization(h.token))
    before = data_counts(h.store)

    new_client_token = generate_session_token()

    response = await h.client.post(
        "/api/v1/sessions/me/rotate",
        headers=authorization(h.token),
        json={"new_session_token": new_client_token},
    )

    assert response.status_code == 200
    body = response.json()
    assert set(body) == {"profile_id", "session_token", "token_type", "created_at"}
    assert body["profile_id"] == str(h.profile_id)
    assert body["token_type"] == "Bearer"
    new_token = body["session_token"]
    assert new_token == new_client_token
    assert new_token.startswith("bd_")
    assert new_token != h.token
    h.db.flush.assert_awaited_once_with()
    h.db.commit.assert_awaited_once_with()
    h.db.rollback.assert_not_awaited()
    old_session = h.store.get(AnonymousSession, h.session_id)
    new_session = h.store.scalar(
        select(AnonymousSession).where(AnonymousSession.token_hash == hash_session_token(new_token))
    )
    assert old_session.revoked_at is not None
    assert new_session.id != old_session.id
    assert new_session.profile_id == h.profile_id
    assert new_session.revoked_at is None
    assert other_session.revoked_at is None
    assert new_session.token_hash == hash_session_token(new_token)
    assert new_session.created_at.replace(tzinfo=UTC) == datetime.fromisoformat(body["created_at"])
    persisted = repr(h.store.execute(select(AnonymousSession.__table__)).all())
    assert new_token not in persisted
    assert h.token not in persisted
    assert data_counts(h.store) == before
    rejected = await h.client.get("/api/v1/sessions/me", headers=authorization(h.token))
    recovered = await h.client.get("/api/v1/sessions/me", headers=authorization(new_token))
    assert rejected.status_code == 401
    assert rejected.headers["WWW-Authenticate"] == "Bearer"
    assert recovered.status_code == 200
    assert recovered.json() == original.json()
    other_recovered = await h.client.get("/api/v1/sessions/me", headers=authorization(other_token))
    assert other_recovered.status_code == 200
    assert other_recovered.json() == original.json()
    assert new_token not in caplog.text
    assert h.token not in caplog.text


async def test_revocation_only_affects_presented_session_and_preserves_profile_data(
    session_client,
) -> None:
    h = session_client
    another_token = generate_session_token()
    another_session = AnonymousSession(
        profile_id=h.profile_id, token_hash=hash_session_token(another_token)
    )
    other_profile = AnonymousProfile()
    foreign_token = generate_session_token()
    other_profile.sessions.append(AnonymousSession(token_hash=hash_session_token(foreign_token)))
    h.store.add_all([another_session, other_profile])
    h.store.add(
        Intention(
            profile_id=h.profile_id,
            category="study",
            category_taxonomy_version="categories-provisional-v1",
            starts_at=datetime.now(UTC),
            ends_at=datetime.now(UTC) + timedelta(hours=1),
        )
    )
    h.store.commit()
    before = data_counts(h.store)

    response = await h.client.delete("/api/v1/sessions/me", headers=authorization(h.token))

    assert response.status_code == 204
    assert response.content == b""
    h.db.commit.assert_awaited_once_with()
    h.db.add.assert_not_called()
    assert h.store.get(AnonymousSession, h.session_id).revoked_at is not None
    assert another_session.revoked_at is None
    assert data_counts(h.store) == before
    for method, path in (
        ("GET", "/api/v1/sessions/me"),
        ("GET", "/api/v1/profiles/me"),
        ("DELETE", "/api/v1/sessions/me"),
        ("POST", "/api/v1/sessions/me/rotate"),
    ):
        assert (
            await h.client.request(method, path, headers=authorization(h.token))
        ).status_code == 401
    for token, profile_id in ((another_token, h.profile_id), (foreign_token, other_profile.id)):
        active = await h.client.get("/api/v1/sessions/me", headers=authorization(token))
        assert active.status_code == 200
        assert active.json()["id"] == str(profile_id)


@pytest.mark.parametrize("method,path", [("POST", "/me/rotate"), ("DELETE", "/me")])
@pytest.mark.parametrize("header", [None, "Basic invalid", "Bearer invalid"])
async def test_session_operations_require_a_valid_bearer(session_client, method, path, header):
    h = session_client
    response = await h.client.request(
        method,
        f"/api/v1/sessions{path}",
        headers={"Authorization": header} if header else {},
        json={"new_session_token": generate_session_token()} if method == "POST" else None,
    )
    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    assert response.json() == {
        "error": {"code": "unauthorized", "message": "A valid anonymous session is required"}
    }
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()


@pytest.mark.parametrize("failure", ["flush", "commit"])
async def test_rotation_failure_rolls_back_revocation_and_replacement(
    session_client, caplog, failure
) -> None:
    h = session_client
    replacement_token = generate_session_token()

    getattr(h.db, failure).side_effect = RuntimeError(f"simulated {failure} failure")

    response = await h.client.post(
        "/api/v1/sessions/me/rotate",
        headers=authorization(h.token),
        json={"new_session_token": replacement_token},
    )

    assert response.status_code == 500
    assert "session_token" not in response.text
    h.db.rollback.assert_awaited_once_with()
    stored = h.store.get(AnonymousSession, h.session_id)
    assert stored.revoked_at is None
    assert h.store.scalar(select(func.count(AnonymousSession.id))) == 1
    assert (
        await h.client.get("/api/v1/sessions/me", headers=authorization(h.token))
    ).status_code == 200
    assert replacement_token not in response.text
    assert replacement_token not in caplog.text
    assert h.token not in caplog.text


async def test_duplicate_token_hash_rolls_back_the_entire_rotation(session_client):
    h = session_client

    response = await h.client.post(
        "/api/v1/sessions/me/rotate",
        headers=authorization(h.token),
        json={"new_session_token": h.token},
    )

    assert response.status_code == 409
    h.db.rollback.assert_awaited_once_with()
    assert h.store.scalar(select(func.count(AnonymousSession.id))) == 1
    assert h.store.get(AnonymousSession, h.session_id).revoked_at is None
    assert h.token not in response.text
    assert (
        await h.client.get("/api/v1/sessions/me", headers=authorization(h.token))
    ).status_code == 200


async def test_failed_revocation_commit_keeps_the_token_active(session_client) -> None:
    h = session_client
    h.db.commit.side_effect = RuntimeError("simulated commit failure")

    response = await h.client.delete("/api/v1/sessions/me", headers=authorization(h.token))

    assert response.status_code == 500
    h.db.rollback.assert_awaited_once_with()
    assert h.store.get(AnonymousSession, h.session_id).revoked_at is None
    assert (
        await h.client.get("/api/v1/sessions/me", headers=authorization(h.token))
    ).status_code == 200


@pytest.mark.parametrize(
    "operation", [sessions.rotate_anonymous_session, sessions.revoke_anonymous_session]
)
async def test_previously_authenticated_session_cannot_win_after_another_rotation(
    session_client, operation
) -> None:
    h = session_client
    stale_session = AnonymousSession(id=h.session_id, profile_id=h.profile_id, revoked_at=None)
    first = await h.client.post(
        "/api/v1/sessions/me/rotate",
        headers=authorization(h.token),
        json={"new_session_token": generate_session_token()},
    )
    assert first.status_code == 200

    with pytest.raises(AuthenticationError):
        if operation is sessions.rotate_anonymous_session:
            await operation(h.db, stale_session, generate_session_token())
        else:
            await operation(h.db, stale_session)

    assert h.store.scalar(select(func.count(AnonymousSession.id))) == 2
    assert (
        h.store.scalar(
            select(func.count(AnonymousSession.id)).where(AnonymousSession.revoked_at.is_(None))
        )
        == 1
    )
    assert (
        await h.client.get(
            "/api/v1/sessions/me", headers=authorization(first.json()["session_token"])
        )
    ).status_code == 200


async def test_cancelled_rotation_rolls_back_before_releasing_the_session(session_client) -> None:
    h = session_client
    current = h.store.get(AnonymousSession, h.session_id)
    h.db.commit.side_effect = asyncio.CancelledError()

    with pytest.raises(asyncio.CancelledError):
        await sessions.rotate_anonymous_session(h.db, current, generate_session_token())

    h.db.rollback.assert_awaited_once_with()
    assert h.store.get(AnonymousSession, h.session_id).revoked_at is None
    assert h.store.scalar(select(func.count(AnonymousSession.id))) == 1


def test_session_rotation_and_revocation_openapi_contract() -> None:
    from app.main import app

    schema = app.openapi()
    rotate = schema["paths"]["/api/v1/sessions/me/rotate"]["post"]
    revoke = schema["paths"]["/api/v1/sessions/me"]["delete"]
    for operation in (rotate, revoke):
        assert operation["security"] == [{"HTTPBearer": []}]

    assert "requestBody" in rotate
    assert "requestBody" not in revoke

    assert rotate["requestBody"]["content"]["application/json"]["schema"] == {
        "$ref": "#/components/schemas/AnonymousSessionRotate"
    }
    assert rotate["responses"]["200"]["content"]["application/json"]["schema"] == {
        "$ref": "#/components/schemas/AnonymousSessionRotated"
    }
    assert set(schema["components"]["schemas"]["AnonymousSessionRotated"]["properties"]) == {
        "profile_id",
        "session_token",
        "token_type",
        "created_at",
    }
    assert "content" not in revoke["responses"]["204"]
