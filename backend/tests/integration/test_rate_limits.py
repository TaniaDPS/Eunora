import asyncio
from secrets import token_hex
from uuid import uuid4

import httpx
import pytest
from pydantic import SecretStr
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.api.rate_limits import enforce_rate_limit
from app.core.config import settings
from app.core.errors import AppError
from app.core.security import generate_session_token
from app.models import AnonymousProfile, RateLimitBucket
from tests.integration.test_anonymous_flow import (
    authorization,
    create_session,
)

pytestmark = pytest.mark.integration


@pytest.fixture
def enabled_limits(monkeypatch) -> None:
    monkeypatch.setattr(settings, "rate_limit_enabled", True)
    monkeypatch.setattr(
        settings,
        "rate_limit_secret",
        SecretStr(token_hex(32)),
    )


def anonymous_payload() -> dict[str, object]:
    return {
        "privacy_notice_acknowledged": True,
        "privacy_notice_version": settings.privacy_notice_version,
        "client_session_token": generate_session_token(),
    }


async def test_anonymous_creation_is_limited_by_ip(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    enabled_limits,
) -> None:
    path = "/api/v1/sessions/anonymous"
    created_ids = []

    for index in range(5):
        response = await client.post(
            path,
            json=anonymous_payload(),
            headers={
                "X-Forwarded-For": f"203.0.113.{index + 1}",
            },
        )

        assert response.status_code == 201
        created_ids.append(response.json()["profile_id"])

    rejected = await client.post(
        path,
        json=anonymous_payload(),
        headers={"X-Forwarded-For": "198.51.100.200"},
    )

    assert rejected.status_code == 429
    assert rejected.json() == {
        "error": {
            "code": "rate_limit_exceeded",
            "message": "Too many requests; retry later",
        }
    }

    retry_after = int(rejected.headers["Retry-After"])
    assert 1 <= retry_after <= 3600

    async with session_factory() as session:
        total = await session.scalar(
            select(func.count(AnonymousProfile.id)).where(AnonymousProfile.id.in_(created_ids))
        )

    assert total == 5


async def test_session_rotation_rate_limit_keeps_last_token_valid(
    client: httpx.AsyncClient,
    enabled_limits,
) -> None:
    _, token = await create_session(client)

    for _ in range(10):
        rotated = await client.post(
            "/api/v1/sessions/me/rotate",
            headers=authorization(token),
            json={"new_session_token": generate_session_token()},
        )

        assert rotated.status_code == 200
        token = rotated.json()["session_token"]

    rejected = await client.post(
        "/api/v1/sessions/me/rotate",
        headers=authorization(token),
        json={"new_session_token": generate_session_token()},
    )

    assert rejected.status_code == 429
    assert "Retry-After" in rejected.headers

    recovered = await client.get(
        "/api/v1/sessions/me",
        headers=authorization(token),
    )

    assert recovered.status_code == 200


async def test_atomic_counter_blocks_concurrent_workers(
    session_factory: async_sessionmaker[AsyncSession],
    enabled_limits,
) -> None:
    scope = "test-concurrent"
    subject = f"profile:{uuid4()}"

    async def attempt() -> str:
        async with session_factory() as session:
            try:
                await enforce_rate_limit(
                    session,
                    scope=scope,
                    subject=subject,
                    max_requests=1,
                    window_seconds=3600,
                )
                return "accepted"
            except AppError as exc:
                assert exc.status_code == 429
                assert exc.code == "rate_limit_exceeded"
                return "limited"

    outcomes = await asyncio.wait_for(
        asyncio.gather(attempt(), attempt()),
        timeout=15,
    )

    assert sorted(outcomes) == ["accepted", "limited"]

    async with session_factory() as session:
        buckets = list(
            await session.scalars(select(RateLimitBucket).where(RateLimitBucket.scope == scope))
        )

    assert len(buckets) == 1
    assert buckets[0].requests == 1
