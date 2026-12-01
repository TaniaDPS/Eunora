import asyncio
from typing import Any
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import settings
from app.core.security import generate_session_token
from app.domain.enums import FocusOutcome
from app.models import FocusSession

pytestmark = pytest.mark.integration
TAXONOMY_VERSION = "categories-provisional-v1"


async def create_session_token(client: httpx.AsyncClient) -> str:
    response = await client.post(
        "/api/v1/sessions/anonymous",
        json={
            "privacy_notice_acknowledged": True,
            "privacy_notice_version": settings.privacy_notice_version,
            "client_session_token": generate_session_token(),
        },
    )
    assert response.status_code == 201
    token = response.json()["session_token"]
    assert isinstance(token, str)
    return token


def authorization(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


async def create_focus_session(
    client: httpx.AsyncClient,
    token: str,
) -> httpx.Response:
    response = await client.post(
        "/api/v1/focus-sessions",
        headers=authorization(token),
        json={
            "client_focus_id": str(uuid4()),
            "category": "study",
            "category_taxonomy_version": TAXONOMY_VERSION,
            "planned_duration_seconds": 1_200,
        },
    )
    assert response.status_code == 201
    return response


def distinct_finish_outcomes() -> tuple[FocusOutcome, FocusOutcome]:
    outcomes = tuple(outcome for outcome in FocusOutcome if outcome != FocusOutcome.ACTIVE)
    assert len(outcomes) >= 2
    return outcomes[0], outcomes[1]


async def test_finish_active_session_and_retry_preserves_original_data(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    token = await create_session_token(client)
    focus = await create_focus_session(client, token)
    focus_id = UUID(focus.json()["id"])
    first_outcome, retry_outcome = distinct_finish_outcomes()

    first_response = await client.patch(
        f"/api/v1/focus-sessions/{focus_id}/finish",
        headers=authorization(token),
        json={"outcome": first_outcome.value},
    )

    assert first_response.status_code == 200
    assert first_response.json()["outcome"] == first_outcome.value
    assert first_response.json()["ended_at"] is not None

    async with session_factory() as session:
        stored = await session.get(FocusSession, focus_id)
        assert stored is not None
        original_outcome = stored.outcome
        original_ended_at = stored.ended_at

    assert original_outcome == first_outcome
    assert original_ended_at is not None

    retry_response = await client.patch(
        f"/api/v1/focus-sessions/{focus_id}/finish",
        headers=authorization(token),
        json={"outcome": retry_outcome.value},
    )

    assert retry_response.status_code == 409

    async with session_factory() as session:
        stored_after_retry = await session.get(FocusSession, focus_id)
        assert stored_after_retry is not None
        assert stored_after_retry.outcome == original_outcome
        assert stored_after_retry.ended_at == original_ended_at


async def test_cannot_finish_session_owned_by_another_profile(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    owner_token = await create_session_token(client)
    other_token = await create_session_token(client)
    focus = await create_focus_session(client, owner_token)
    focus_id = UUID(focus.json()["id"])
    outcome, _ = distinct_finish_outcomes()

    response = await client.patch(
        f"/api/v1/focus-sessions/{focus_id}/finish",
        headers=authorization(other_token),
        json={"outcome": outcome.value},
    )

    assert response.status_code == 404

    async with session_factory() as session:
        stored = await session.get(FocusSession, focus_id)
        assert stored is not None
        assert stored.outcome == FocusOutcome.ACTIVE
        assert stored.ended_at is None


async def test_concurrent_finishes_allow_only_one_success(
    client: httpx.AsyncClient,
    session_factory: async_sessionmaker[AsyncSession],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    token = await create_session_token(client)
    focus = await create_focus_session(client, token)
    focus_id = UUID(focus.json()["id"])
    first_outcome, second_outcome = distinct_finish_outcomes()
    headers = authorization(token)

    original_scalar = AsyncSession.scalar
    original_commit = AsyncSession.commit

    first_lock_acquired = asyncio.Event()
    first_commit_reached = asyncio.Event()
    release_first_commit = asyncio.Event()
    second_lock_query_started = asyncio.Event()

    lock_query_count = 0
    first_finish_commit_paused = False

    async def tracked_scalar(
        db_session: AsyncSession,
        statement: Any,
        *args: Any,
        **kwargs: Any,
    ) -> Any:
        nonlocal lock_query_count

        if "FOR UPDATE" not in str(statement).upper():
            return await original_scalar(db_session, statement, *args, **kwargs)

        lock_query_count += 1
        query_number = lock_query_count

        if query_number == 2:
            second_lock_query_started.set()

        result = await original_scalar(db_session, statement, *args, **kwargs)

        if query_number == 1:
            first_lock_acquired.set()

        return result

    async def controlled_commit(db_session: AsyncSession) -> None:
        nonlocal first_finish_commit_paused

        if first_lock_acquired.is_set() and not first_finish_commit_paused:
            first_finish_commit_paused = True
            first_commit_reached.set()
            await release_first_commit.wait()

        await original_commit(db_session)

    monkeypatch.setattr(AsyncSession, "scalar", tracked_scalar)
    monkeypatch.setattr(AsyncSession, "commit", controlled_commit)

    first_task = asyncio.create_task(
        client.patch(
            f"/api/v1/focus-sessions/{focus_id}/finish",
            headers=headers,
            json={"outcome": first_outcome.value},
        )
    )
    second_task: asyncio.Task[httpx.Response] | None = None

    try:
        await asyncio.wait_for(first_commit_reached.wait(), timeout=3)

        second_task = asyncio.create_task(
            client.patch(
                f"/api/v1/focus-sessions/{focus_id}/finish",
                headers=headers,
                json={"outcome": second_outcome.value},
            )
        )

        await asyncio.wait_for(second_lock_query_started.wait(), timeout=3)
        await asyncio.sleep(0)

        assert not second_task.done()
    except Exception:
        release_first_commit.set()
        tasks = [first_task]
        if second_task is not None:
            tasks.append(second_task)
        await asyncio.gather(*tasks, return_exceptions=True)
        raise

    release_first_commit.set()
    assert second_task is not None

    first_response, second_response = await asyncio.wait_for(
        asyncio.gather(first_task, second_task),
        timeout=5,
    )

    assert first_response.status_code == 200
    assert second_response.status_code == 409

    async with session_factory() as session:
        stored = await session.get(FocusSession, focus_id)
        assert stored is not None
        assert stored.outcome == first_outcome
        assert stored.outcome != second_outcome
        assert stored.ended_at is not None
