import asyncio
from typing import Any
from uuid import UUID

import httpx
import pytest
from sqlalchemy import Select, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import settings
from app.core.security import generate_session_token, hash_session_token
from app.models import AnonymousSession

pytestmark = pytest.mark.integration


async def test_concurrent_rotations_of_the_same_bearer_allow_only_one_replacement(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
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
    profile_id = UUID(created.json()["profile_id"])
    token_hash = hash_session_token(token)
    original_scalar = AsyncSession.scalar
    both_authenticated = asyncio.Event()
    authentication_count = 0

    async def synchronize_authentication(
        db: AsyncSession, statement: Any, *args: Any, **kwargs: Any
    ) -> Any:
        nonlocal authentication_count
        result = await original_scalar(db, statement, *args, **kwargs)
        if (
            isinstance(statement, Select)
            and statement.column_descriptions[0]["expr"] is AnonymousSession
            and result is not None
            and result.token_hash == token_hash
        ):
            authentication_count += 1
            if authentication_count == 2:
                both_authenticated.set()
            await asyncio.wait_for(both_authenticated.wait(), timeout=10)
        return result

    monkeypatch.setattr(AsyncSession, "scalar", synchronize_authentication)

    first_replacement = generate_session_token()
    second_replacement = generate_session_token()

    first, second = await asyncio.wait_for(
        asyncio.gather(
            client.post(
                "/api/v1/sessions/me/rotate",
                headers={"Authorization": f"Bearer {token}"},
                json={"new_session_token": first_replacement},
            ),
            client.post(
                "/api/v1/sessions/me/rotate",
                headers={"Authorization": f"Bearer {token}"},
                json={"new_session_token": second_replacement},
            ),
        ),
        timeout=20,
    )

    assert authentication_count == 2
    assert sorted([first.status_code, second.status_code]) == [200, 401]
    winner = first if first.status_code == 200 else second
    loser = second if first.status_code == 200 else first
    new_token = winner.json()["session_token"]
    assert new_token in {first_replacement, second_replacement}
    assert new_token != token
    assert winner.json()["profile_id"] == str(profile_id)
    assert "session_token" not in loser.json()
    assert loser.headers["WWW-Authenticate"] == "Bearer"
    async with session_factory() as db:
        rows = list(
            await db.scalars(
                select(AnonymousSession).where(AnonymousSession.profile_id == profile_id)
            )
        )
    assert len(rows) == 2
    old = next(row for row in rows if row.token_hash == token_hash)
    active = [row for row in rows if row.revoked_at is None]
    assert old.revoked_at is not None
    assert len(active) == 1
    assert active[0].token_hash == hash_session_token(new_token)
    assert (
        await client.get("/api/v1/sessions/me", headers={"Authorization": f"Bearer {token}"})
    ).status_code == 401
    recovered = await client.get(
        "/api/v1/sessions/me", headers={"Authorization": f"Bearer {new_token}"}
    )
    assert recovered.status_code == 200
    assert recovered.json()["id"] == str(profile_id)
