from datetime import UTC, datetime
from uuid import UUID

import httpx
import pytest
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.models import InterventionPreference
from app.services.metrics import _time_is_quiet
from tests.integration.test_anonymous_flow import (
    authorization,
    create_session,
)

pytestmark = pytest.mark.integration


async def test_local_quiet_hours_are_persisted_without_offsets(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    profile_id, token = await create_session(client)
    headers = authorization(token)

    response = await client.put(
        "/api/v1/profiles/me/intervention-preferences",
        headers=headers,
        json={
            "quiet_start": "22:00:00",
            "quiet_end": "07:00:00",
            "time_zone": "America/Santiago",
            "max_per_24_hours": 4,
        },
    )

    assert response.status_code == 200
    assert response.json()["quiet_start"] == "22:00:00"
    assert response.json()["quiet_end"] == "07:00:00"
    assert response.json()["time_zone"] == "America/Santiago"

    async with session_factory() as db:
        stored = await db.get(
            InterventionPreference,
            UUID(profile_id),
        )

        assert stored is not None
        assert stored.quiet_start is not None
        assert stored.quiet_end is not None

        assert stored.quiet_start.tzinfo is None
        assert stored.quiet_end.tzinfo is None

        assert stored.time_zone == "America/Santiago"

        during_quiet = datetime(2026, 1, 15, 1, 30, tzinfo=UTC)
        outside_quiet = datetime(2026, 1, 15, 14, 0, tzinfo=UTC)

        assert _time_is_quiet(during_quiet, stored) is True
        assert _time_is_quiet(outside_quiet, stored) is False


@pytest.mark.parametrize(
    ("field", "invalid_time"),
    [
        ("quiet_start", "22:00:00-03:00"),
        ("quiet_start", "22:00:00Z"),
        ("quiet_end", "07:00:00+00:00"),
        ("quiet_end", "07:00:00-03:00"),
    ],
)
async def test_offset_rejection_preserves_existing_preferences(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    field: str,
    invalid_time: str,
) -> None:
    profile_id, token = await create_session(client)
    headers = authorization(token)
    path = "/api/v1/profiles/me/intervention-preferences"

    valid_payload = {
        "quiet_start": "22:00:00",
        "quiet_end": "07:00:00",
        "time_zone": "America/Santiago",
        "max_per_24_hours": 4,
    }

    created = await client.put(
        path,
        headers=headers,
        json=valid_payload,
    )

    assert created.status_code == 200

    invalid_payload = {
        **valid_payload,
        field: invalid_time,
        "max_per_24_hours": 0,
    }

    rejected = await client.put(
        path,
        headers=headers,
        json=invalid_payload,
    )

    assert rejected.status_code == 422
    assert rejected.json()["error"]["code"] == "validation_error"

    current = await client.get(path, headers=headers)

    assert current.status_code == 200
    assert current.json() == created.json()

    async with session_factory() as db:
        stored = await db.get(
            InterventionPreference,
            UUID(profile_id),
        )

        assert stored is not None
        assert stored.quiet_start is not None
        assert stored.quiet_end is not None
        assert stored.quiet_start.tzinfo is None
        assert stored.quiet_end.tzinfo is None

        assert stored.max_per_24_hours == 4
        assert stored.time_zone == "America/Santiago"
