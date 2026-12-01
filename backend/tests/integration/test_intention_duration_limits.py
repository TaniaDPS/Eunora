from datetime import UTC, datetime, timedelta
from uuid import UUID

import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.domain.intention_limits import MAX_INTENTION_DURATION_SECONDS
from app.models import Intention
from tests.integration.test_anonymous_flow import (
    authorization,
    create_session,
)

pytestmark = pytest.mark.integration

VERSION = "categories-provisional-v1"
START = datetime(2026, 10, 2, 12, tzinfo=UTC)


@pytest.mark.parametrize(
    ("duration_seconds", "expected_status"),
    [
        (1, 201),
        (MAX_INTENTION_DURATION_SECONDS, 201),
        (MAX_INTENTION_DURATION_SECONDS + 1, 422),
        (2_147_483_648, 422),
    ],
)
async def test_intention_duration_limits_before_insert(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    duration_seconds: int,
    expected_status: int,
) -> None:
    profile_id, token = await create_session(client)

    payload = {
        "category": "study",
        "category_taxonomy_version": VERSION,
        "starts_at": START.isoformat(),
        "ends_at": (START + timedelta(seconds=duration_seconds)).isoformat(),
    }

    response = await client.post(
        "/api/v1/intentions",
        headers=authorization(token),
        json=payload,
    )

    assert response.status_code == expected_status

    if expected_status == 422:
        assert response.json()["error"]["code"] == "validation_error"

    async with session_factory() as db:
        total = await db.scalar(
            select(func.count(Intention.id)).where(Intention.profile_id == UUID(profile_id))
        )

    assert total == (1 if expected_status == 201 else 0)


async def test_intention_without_end_remains_allowed(
    client: httpx.AsyncClient,
) -> None:
    _, token = await create_session(client)

    response = await client.post(
        "/api/v1/intentions",
        headers=authorization(token),
        json={
            "category": "study",
            "category_taxonomy_version": VERSION,
            "starts_at": START.isoformat(),
            "ends_at": None,
        },
    )

    assert response.status_code == 201
    assert response.json()["ends_at"] is None
