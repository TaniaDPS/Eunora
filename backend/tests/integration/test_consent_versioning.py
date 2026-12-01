import asyncio
from contextvars import ContextVar
from datetime import UTC, datetime, timedelta
from unittest.mock import Mock
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy import func, select, text

from app.core.config import settings
from app.core.security import generate_session_token
from app.db.session import get_db
from app.domain.enums import ConsentAction, ConsentType
from app.main import app
from app.models import AnonymousProfile, AnonymousSession, ConsentEvent, UsageMetric
from app.services import consents, sessions
from app.services.consents import current_notice_version
from tests.integration.test_anonymous_flow import authorization, create_session, metric_payload

pytestmark = pytest.mark.integration
VERSION_ERROR = {
    "error": {
        "code": "consent_version_mismatch",
        "message": "The submitted notice version is not current",
    }
}
USAGE_ERROR = {
    "error": {
        "code": "usage_metrics_consent_required",
        "message": "Active consent is required to process usage metrics",
    }
}


@pytest.fixture(autouse=True)
def frozen_consent_clock(monkeypatch):
    clock = Mock(wraps=datetime)
    clock.now.return_value = datetime.now(UTC)
    monkeypatch.setattr(consents, "datetime", clock)

    def initial_consent_event(**kwargs):
        return ConsentEvent(occurred_at=clock.now.return_value, **kwargs)

    # Freeze the initial acknowledgment too, without manufacturing chronology.
    monkeypatch.setattr(sessions, "ConsentEvent", initial_consent_event)
    return clock


async def submit_event(client, token, consent_type, version=None, action=None):
    return await client.post(
        "/api/v1/privacy/consent-events",
        headers=authorization(token),
        json={
            "consent_type": consent_type.value,
            "action": action
            or ("acknowledged" if consent_type == ConsentType.PRIVACY_NOTICE else "granted"),
            "notice_version": version
            if version is not None
            else current_notice_version(consent_type),
        },
    )


async def states(client, token):
    response = await client.get("/api/v1/privacy/consents", headers=authorization(token))
    assert response.status_code == 200
    return {item["consent_type"]: item for item in response.json()}


async def history(client, token):
    response = await client.get("/api/v1/privacy/consent-events", headers=authorization(token))
    assert response.status_code == 200
    return response.json()


@pytest.fixture
async def owned_session(client):
    profile_id, token = await create_session(client)
    return UUID(profile_id), token


@pytest.mark.parametrize("old_metric", [False, True])
async def test_version_change_reconsent_and_old_revocation_preserve_history_and_metric_access(
    client: httpx.AsyncClient, session_factory, owned_session, monkeypatch, old_metric
) -> None:
    profile_id, token = owned_session
    consent_type = ConsentType.USAGE_METRICS_PROCESSING
    previous_version = settings.usage_metrics_notice_version
    original = await submit_event(client, token, consent_type)
    assert original.status_code == 201
    original_body = original.json()
    initial_history = await history(client, token)
    assert (await states(client, token))[consent_type.value]["is_active"] is True
    first_payload = metric_payload()
    if old_metric:
        end = datetime.now(UTC) - timedelta(hours=1)
        first_payload["window_start"] = (end - timedelta(minutes=20)).isoformat()
        first_payload["window_end"] = end.isoformat()
    accepted = await client.post(
        "/api/v1/usage-metrics", headers=authorization(token), json=first_payload
    )
    assert accepted.status_code == 201

    monkeypatch.setattr(settings, "usage_metrics_notice_version", "metrics-new")
    outdated = (await states(client, token))[consent_type.value]
    assert outdated["notice_version"] == previous_version
    assert outdated["required_notice_version"] == "metrics-new"
    assert outdated["is_current"] is False
    assert outdated["is_active"] is False
    assert await history(client, token) == initial_history
    next_payload = {**first_payload, "client_metric_id": str(uuid4()), "observed_category": "work"}
    blocked = await client.post(
        "/api/v1/usage-metrics", headers=authorization(token), json=next_payload
    )
    assert blocked.status_code == 403
    assert blocked.json() == USAGE_ERROR
    rejected_grant = await submit_event(client, token, consent_type, previous_version)
    assert rejected_grant.status_code == 409
    assert rejected_grant.json() == VERSION_ERROR
    assert await history(client, token) == initial_history

    current_grant = await submit_event(client, token, consent_type)
    assert current_grant.status_code == 201
    restored = (await states(client, token))[consent_type.value]
    assert restored["is_current"] is True
    assert restored["is_active"] is True
    assert (
        await client.post("/api/v1/usage-metrics", headers=authorization(token), json=next_payload)
    ).status_code == 201
    revoked = await submit_event(client, token, consent_type, previous_version, "revoked")
    assert revoked.status_code == 201
    revoked_state = (await states(client, token))[consent_type.value]
    assert revoked_state["notice_version"] == previous_version
    assert revoked_state["is_current"] is False
    assert revoked_state["is_active"] is False
    after_revocation = await client.post(
        "/api/v1/usage-metrics", headers=authorization(token), json=next_payload
    )
    assert after_revocation.status_code == 403
    assert after_revocation.json() == USAGE_ERROR
    reconsented = await submit_event(client, token, consent_type)
    assert reconsented.status_code == 201
    replay = await client.post(
        "/api/v1/usage-metrics", headers=authorization(token), json=first_payload
    )
    assert replay.status_code == 200
    assert replay.json() == {**accepted.json(), "replayed": True}

    final_history = await history(client, token)
    expected_new = [reconsented.json(), revoked.json(), current_grant.json()]
    assert final_history == expected_new + initial_history
    assert (
        next(item for item in final_history if item["id"] == original_body["id"]) == original_body
    )
    async with session_factory() as session:
        original_event = await session.get(ConsentEvent, UUID(original_body["id"]))
        assert original_event is not None
        assert original_event.action == ConsentAction.GRANTED
        assert original_event.notice_version == previous_version
        assert original_event.occurred_at == datetime.fromisoformat(original_body["occurred_at"])
        assert (
            await session.scalar(
                select(func.count(UsageMetric.id)).where(UsageMetric.profile_id == profile_id)
            )
        ) == 2


@pytest.mark.parametrize("consent_type", list(ConsentType))
@pytest.mark.parametrize("version", ["previous-v0", "future-v99"])
async def test_rejected_versions_do_not_create_or_modify_events(
    client, owned_session, consent_type, version
) -> None:
    _, token = owned_session
    before = await history(client, token)
    rejected = await submit_event(client, token, consent_type, version)
    assert rejected.status_code == 409
    assert rejected.json() == VERSION_ERROR
    assert await history(client, token) == before


@pytest.mark.parametrize("version", ["privacy-v0", "privacy-v99"])
async def test_invalid_anonymous_session_creates_no_profile_session_or_event(
    client, session_factory, version
) -> None:
    models = (AnonymousProfile, AnonymousSession, ConsentEvent)
    async with session_factory() as session:
        before = [await session.scalar(select(func.count(model.id))) for model in models]
    rejected = await client.post(
        "/api/v1/sessions/anonymous",
        json={
            "privacy_notice_acknowledged": True,
            "privacy_notice_version": version,
            "client_session_token": generate_session_token(),
        },
    )

    assert rejected.status_code == 409
    assert rejected.json() == VERSION_ERROR
    async with session_factory() as session:
        after = [await session.scalar(select(func.count(model.id))) for model in models]
    assert after == before


async def test_privacy_notice_change_requires_new_acknowledgment_and_preserves_old_event(
    client, owned_session, monkeypatch
) -> None:
    _, token = owned_session
    original = await history(client, token)
    previous_version = settings.privacy_notice_version
    initial = (await states(client, token))[ConsentType.PRIVACY_NOTICE.value]
    assert initial["is_current"] is True
    assert initial["is_active"] is True
    monkeypatch.setattr(settings, "privacy_notice_version", "privacy-next")
    outdated = (await states(client, token))[ConsentType.PRIVACY_NOTICE.value]
    assert outdated["is_current"] is False
    assert outdated["is_active"] is False
    assert outdated["notice_version"] == previous_version
    assert outdated["required_notice_version"] == "privacy-next"
    acknowledged = await submit_event(client, token, ConsentType.PRIVACY_NOTICE)
    assert acknowledged.status_code == 201
    current = (await states(client, token))[ConsentType.PRIVACY_NOTICE.value]
    assert current["is_current"] is True
    assert current["is_active"] is True
    assert await history(client, token) == [acknowledged.json(), *original]


async def test_training_version_and_revocation_are_independent_from_metric_processing(
    client, owned_session, monkeypatch
) -> None:
    _, token = owned_session
    training = await submit_event(client, token, ConsentType.MODEL_TRAINING)
    assert training.status_code == 201
    assert (await states(client, token))[ConsentType.MODEL_TRAINING.value]["is_active"] is True
    rejected = await client.post(
        "/api/v1/usage-metrics", headers=authorization(token), json=metric_payload()
    )
    assert rejected.status_code == 403
    usage = await submit_event(client, token, ConsentType.USAGE_METRICS_PROCESSING)
    assert usage.status_code == 201
    previous_training_version = settings.model_training_notice_version
    monkeypatch.setattr(settings, "model_training_notice_version", "training-next")
    state = await states(client, token)
    assert state[ConsentType.MODEL_TRAINING.value]["is_active"] is False
    assert state[ConsentType.USAGE_METRICS_PROCESSING.value]["is_active"] is True
    revoked = await submit_event(
        client, token, ConsentType.MODEL_TRAINING, previous_training_version, "revoked"
    )
    assert revoked.status_code == 201
    accepted = await client.post(
        "/api/v1/usage-metrics", headers=authorization(token), json=metric_payload()
    )
    assert accepted.status_code == 201
    assert (await states(client, token))[ConsentType.USAGE_METRICS_PROCESSING.value][
        "is_active"
    ] is True


async def test_profiles_cannot_read_use_or_revoke_another_profiles_consent(
    client, owned_session
) -> None:
    _, owner_token = owned_session
    other_profile_id, other_token = await create_session(client)
    granted = await submit_event(client, owner_token, ConsentType.USAGE_METRICS_PROCESSING)
    assert granted.status_code == 201
    owner_history = await history(client, owner_token)
    other_history = await history(client, other_token)
    assert all(item["id"] not in {event["id"] for event in owner_history} for item in other_history)
    assert (await states(client, other_token))[ConsentType.USAGE_METRICS_PROCESSING.value] == {
        "consent_type": "usage_metrics_processing",
        "is_active": False,
        "last_action": None,
        "notice_version": None,
        "occurred_at": None,
        "required_notice_version": settings.usage_metrics_notice_version,
        "is_current": False,
    }
    blocked = await client.post(
        "/api/v1/usage-metrics", headers=authorization(other_token), json=metric_payload()
    )
    assert blocked.status_code == 403
    assert blocked.json() == USAGE_ERROR
    forged = await client.post(
        "/api/v1/privacy/consent-events",
        headers=authorization(owner_token),
        json={
            "profile_id": other_profile_id,
            "consent_type": "usage_metrics_processing",
            "action": "revoked",
            "notice_version": settings.usage_metrics_notice_version,
        },
    )
    assert forged.status_code == 422
    own_revocation = await submit_event(
        client, other_token, ConsentType.USAGE_METRICS_PROCESSING, "old-notice", "revoked"
    )
    assert own_revocation.status_code == 201
    assert await history(client, owner_token) == owner_history
    assert (await states(client, owner_token))[ConsentType.USAGE_METRICS_PROCESSING.value][
        "is_active"
    ] is True
    assert (await states(client, other_token))[ConsentType.USAGE_METRICS_PROCESSING.value][
        "is_active"
    ] is False
    assert (
        await client.post(
            "/api/v1/usage-metrics", headers=authorization(owner_token), json=metric_payload()
        )
    ).status_code == 201


async def test_timestamp_ties_use_id_and_latest_revocation_across_versions(
    client, session_factory, owned_session
) -> None:
    profile_id, token = owned_session
    smaller_id, larger_id = sorted([uuid4(), uuid4()])
    instant = datetime.now(UTC)
    async with session_factory() as session:
        session.add_all(
            [
                ConsentEvent(
                    id=smaller_id,
                    profile_id=profile_id,
                    consent_type=ConsentType.USAGE_METRICS_PROCESSING,
                    action=ConsentAction.GRANTED,
                    notice_version=settings.usage_metrics_notice_version,
                    occurred_at=instant,
                ),
                ConsentEvent(
                    id=larger_id,
                    profile_id=profile_id,
                    consent_type=ConsentType.USAGE_METRICS_PROCESSING,
                    action=ConsentAction.REVOKED,
                    notice_version="old-notice",
                    occurred_at=instant,
                ),
            ]
        )
        await session.commit()
    ordered = await history(client, token)
    assert [event["id"] for event in ordered[:2]] == [str(larger_id), str(smaller_id)]
    state = (await states(client, token))[ConsentType.USAGE_METRICS_PROCESSING.value]
    assert state["last_action"] == "revoked"
    assert state["notice_version"] == "old-notice"
    assert state["is_current"] is False
    assert state["is_active"] is False
    assert len(ordered) == 3


@pytest.mark.parametrize("last_action", ["revoked", "granted"])
async def test_concurrent_requests_wait_for_profile_lock_and_preserve_history(
    client, session_factory, owned_session, monkeypatch, frozen_consent_clock, last_action
) -> None:
    profile_id, token = owned_session
    consent_type = ConsentType.USAGE_METRICS_PROCESSING
    initial = await submit_event(client, token, consent_type)
    assert initial.status_code == 201
    before = await history(client, token)
    first_action = "granted" if last_action == "revoked" else "revoked"
    role = ContextVar("consent_request_role")
    first_locked = asyncio.Event()
    second_attempting = asyncio.Event()
    second_locked = asyncio.Event()
    release_first = asyncio.Event()
    first_committing = asyncio.Event()
    committed = set()
    backend_pids = {}
    observed_blocking = []
    smaller_id, larger_id = sorted([uuid4(), uuid4()])
    ids = {"first": larger_id, "second": smaller_id}

    async def coordinated_db():
        request_role = role.get()
        async with session_factory() as session:
            backend_pids[request_role] = await session.scalar(text("SELECT pg_backend_pid()"))
            scalar = session.scalar
            commit = session.commit
            add = session.add

            async def coordinated_scalar(statement, *args, **kwargs):
                is_profile_lock = str(statement.compile(dialect=session.bind.dialect)).endswith(
                    "FOR UPDATE"
                )
                if is_profile_lock and request_role == "second":
                    second_attempting.set()
                result = await scalar(statement, *args, **kwargs)
                if is_profile_lock:
                    assert result == profile_id
                    if request_role == "first":
                        first_locked.set()
                        await release_first.wait()
                    else:
                        assert first_committing.is_set()
                        second_locked.set()
                return result

            async def coordinated_commit():
                if request_role == "first":
                    first_committing.set()
                await commit()
                committed.add(request_role)

            def deterministic_id(entity):
                if isinstance(entity, ConsentEvent):
                    entity.id = ids[request_role]
                add(entity)

            monkeypatch.setattr(session, "scalar", coordinated_scalar)
            monkeypatch.setattr(session, "commit", coordinated_commit)
            monkeypatch.setattr(session, "add", deterministic_id)
            yield session

    async def request(request_role, action):
        context_token = role.set(request_role)
        try:
            if request_role == "second":
                await first_locked.wait()
            return await submit_event(client, token, consent_type, action=action)
        finally:
            role.reset(context_token)

    async def release_after_database_confirms_wait():
        await second_attempting.wait()
        assert backend_pids["first"] != backend_pids["second"]
        async with session_factory() as observer:
            while True:
                blockers = await observer.scalar(
                    text("SELECT pg_blocking_pids(:pid)"), {"pid": backend_pids["second"]}
                )
                if backend_pids["first"] in blockers:
                    observed_blocking.extend(blockers)
                    break
                await asyncio.sleep(0.01)
        # Check an actual PostgreSQL wait, rather than assuming one from a delay.
        assert not second_locked.is_set()
        assert not committed
        release_first.set()

    # The two HTTP calls use independent transactions and overlap while the first
    # owns the row lock. The third coroutine observes the DB before allowing commit.
    with monkeypatch.context() as overrides:
        overrides.setitem(app.dependency_overrides, get_db, coordinated_db)
        tasks = [
            asyncio.create_task(request("first", first_action)),
            asyncio.create_task(request("second", last_action)),
            asyncio.create_task(release_after_database_confirms_wait()),
        ]
        try:
            async with asyncio.timeout(20):
                first, second, _ = await asyncio.gather(*tasks)
        finally:
            release_first.set()
            for task in tasks:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
    assert first.status_code == second.status_code == 201
    assert observed_blocking == [backend_pids["first"]]
    assert second_locked.is_set()
    assert committed == {"first", "second"}
    first_body, second_body = first.json(), second.json()
    first_at, second_at = (
        datetime.fromisoformat(event["occurred_at"]) for event in (first_body, second_body)
    )
    assert first_at.tzinfo is not None and second_at.tzinfo is not None
    assert second_at == first_at + timedelta(microseconds=1)
    assert first_at > datetime.fromisoformat(initial.json()["occurred_at"])
    assert frozen_consent_clock.now.call_count == 3
    assert UUID(second_body["id"]) < UUID(first_body["id"])
    final_history = await history(client, token)
    assert final_history == [second_body, first_body, *before]
    assert len({event["id"] for event in final_history}) == len(before) + 2
    state = (await states(client, token))[consent_type.value]
    assert state["last_action"] == last_action
    assert state["is_current"] is True
    assert state["is_active"] is (last_action == "granted")
    async with session_factory() as session:
        stored = (
            await session.scalars(
                select(ConsentEvent)
                .where(
                    ConsentEvent.profile_id == profile_id,
                    ConsentEvent.consent_type == consent_type,
                )
                .order_by(ConsentEvent.occurred_at, ConsentEvent.id)
            )
        ).all()
        assert [event.id for event in stored] == [
            UUID(initial.json()["id"]),
            ids["first"],
            ids["second"],
        ]
        assert stored[0].occurred_at < stored[1].occurred_at < stored[2].occurred_at
        assert stored[-1].action.value == last_action


async def test_metric_that_locks_first_commits_before_concurrent_revocation(
    client, session_factory, owned_session, monkeypatch
) -> None:
    profile_id, token = owned_session
    consent_type = ConsentType.USAGE_METRICS_PROCESSING
    granted = await submit_event(client, token, consent_type)
    assert granted.status_code == 201

    role = ContextVar("metric_consent_request_role")
    metric_locked = asyncio.Event()
    revocation_attempting = asyncio.Event()
    revocation_locked = asyncio.Event()
    release_metric = asyncio.Event()
    backend_pids = {}
    observed_blocking = []
    committed = set()

    async def coordinated_db():
        request_role = role.get()
        async with session_factory() as session:
            backend_pids[request_role] = await session.scalar(text("SELECT pg_backend_pid()"))
            scalar = session.scalar
            commit = session.commit

            async def coordinated_scalar(statement, *args, **kwargs):
                is_profile_lock = str(statement.compile(dialect=session.bind.dialect)).endswith(
                    "FOR UPDATE"
                )
                if is_profile_lock and request_role == "revocation":
                    revocation_attempting.set()
                result = await scalar(statement, *args, **kwargs)
                if is_profile_lock:
                    assert result == profile_id
                    if request_role == "metric":
                        metric_locked.set()
                        await release_metric.wait()
                    else:
                        revocation_locked.set()
                return result

            async def coordinated_commit():
                await commit()
                committed.add(request_role)

            monkeypatch.setattr(session, "scalar", coordinated_scalar)
            monkeypatch.setattr(session, "commit", coordinated_commit)
            yield session

    async def request(request_role):
        context_token = role.set(request_role)
        try:
            if request_role == "revocation":
                await metric_locked.wait()
                return await submit_event(
                    client,
                    token,
                    consent_type,
                    action="revoked",
                )
            return await client.post(
                "/api/v1/usage-metrics",
                headers=authorization(token),
                json=metric_payload(),
            )
        finally:
            role.reset(context_token)

    async def release_after_database_confirms_wait():
        await revocation_attempting.wait()
        assert backend_pids["metric"] != backend_pids["revocation"]
        async with session_factory() as observer:
            while True:
                blockers = await observer.scalar(
                    text("SELECT pg_blocking_pids(:pid)"),
                    {"pid": backend_pids["revocation"]},
                )
                if backend_pids["metric"] in blockers:
                    observed_blocking.extend(blockers)
                    break
                await asyncio.sleep(0.01)
        assert not revocation_locked.is_set()
        assert not committed
        release_metric.set()

    with monkeypatch.context() as overrides:
        overrides.setitem(app.dependency_overrides, get_db, coordinated_db)
        tasks = [
            asyncio.create_task(request("metric")),
            asyncio.create_task(request("revocation")),
            asyncio.create_task(release_after_database_confirms_wait()),
        ]
        try:
            async with asyncio.timeout(20):
                metric_response, revocation_response, _ = await asyncio.gather(*tasks)
        finally:
            release_metric.set()
            for task in tasks:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)

    assert metric_response.status_code == 201
    assert revocation_response.status_code == 201
    assert observed_blocking == [backend_pids["metric"]]
    assert revocation_locked.is_set()
    assert committed == {"metric", "revocation"}
    state = (await states(client, token))[consent_type.value]
    assert state["last_action"] == "revoked"
    assert state["is_active"] is False
    async with session_factory() as session:
        metric_count = await session.scalar(
            select(func.count(UsageMetric.id)).where(UsageMetric.profile_id == profile_id)
        )
        assert metric_count == 1


async def test_revocation_that_locks_first_blocks_concurrent_metric(
    client, session_factory, owned_session, monkeypatch
) -> None:
    profile_id, token = owned_session
    consent_type = ConsentType.USAGE_METRICS_PROCESSING
    granted = await submit_event(client, token, consent_type)
    assert granted.status_code == 201
    granted_id = UUID(granted.json()["id"])

    role = ContextVar("revocation_metric_request_role")
    revocation_locked = asyncio.Event()
    metric_preloaded_consent = asyncio.Event()
    metric_attempting = asyncio.Event()
    metric_locked = asyncio.Event()
    release_revocation = asyncio.Event()
    backend_pids = {}
    observed_blocking = []
    committed = set()

    async def coordinated_db():
        request_role = role.get()
        async with session_factory() as session:
            backend_pids[request_role] = await session.scalar(text("SELECT pg_backend_pid()"))
            if request_role == "metric":
                cached_grant = await session.get(ConsentEvent, granted_id)
                assert cached_grant is not None
                assert cached_grant.action == ConsentAction.GRANTED
                metric_preloaded_consent.set()

            scalar = session.scalar
            commit = session.commit

            async def coordinated_scalar(statement, *args, **kwargs):
                is_profile_lock = str(statement.compile(dialect=session.bind.dialect)).endswith(
                    "FOR UPDATE"
                )
                if is_profile_lock and request_role == "metric":
                    metric_attempting.set()
                result = await scalar(statement, *args, **kwargs)
                if is_profile_lock:
                    assert result == profile_id
                    if request_role == "revocation":
                        revocation_locked.set()
                        await release_revocation.wait()
                    else:
                        metric_locked.set()
                return result

            async def coordinated_commit():
                await commit()
                committed.add(request_role)

            monkeypatch.setattr(session, "scalar", coordinated_scalar)
            monkeypatch.setattr(session, "commit", coordinated_commit)
            yield session

    async def request(request_role):
        context_token = role.set(request_role)
        try:
            if request_role == "metric":
                await revocation_locked.wait()
                return await client.post(
                    "/api/v1/usage-metrics",
                    headers=authorization(token),
                    json=metric_payload(),
                )
            return await submit_event(
                client,
                token,
                consent_type,
                action="revoked",
            )
        finally:
            role.reset(context_token)

    async def release_after_database_confirms_wait():
        await metric_preloaded_consent.wait()
        await metric_attempting.wait()
        assert backend_pids["revocation"] != backend_pids["metric"]
        async with session_factory() as observer:
            while True:
                blockers = await observer.scalar(
                    text("SELECT pg_blocking_pids(:pid)"),
                    {"pid": backend_pids["metric"]},
                )
                if backend_pids["revocation"] in blockers:
                    observed_blocking.extend(blockers)
                    break
                await asyncio.sleep(0.01)
        assert not metric_locked.is_set()
        assert not committed
        release_revocation.set()

    with monkeypatch.context() as overrides:
        overrides.setitem(app.dependency_overrides, get_db, coordinated_db)
        tasks = [
            asyncio.create_task(request("revocation")),
            asyncio.create_task(request("metric")),
            asyncio.create_task(release_after_database_confirms_wait()),
        ]
        try:
            async with asyncio.timeout(20):
                revocation_response, metric_response, _ = await asyncio.gather(*tasks)
        finally:
            release_revocation.set()
            for task in tasks:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)

    assert revocation_response.status_code == 201
    assert metric_response.status_code == 403
    assert metric_response.json() == USAGE_ERROR
    assert observed_blocking == [backend_pids["revocation"]]
    assert metric_locked.is_set()
    assert committed == {"revocation"}
    state = (await states(client, token))[consent_type.value]
    assert state["last_action"] == "revoked"
    assert state["is_active"] is False
    async with session_factory() as session:
        metric_count = await session.scalar(
            select(func.count(UsageMetric.id)).where(UsageMetric.profile_id == profile_id)
        )
        assert metric_count == 0


async def test_consent_history_is_bounded_by_default_in_postgres(
    client,
    session_factory,
    owned_session,
) -> None:
    profile_id, token = owned_session
    path = "/api/v1/privacy/consent-events"

    base_time = datetime.now(UTC) - timedelta(days=1)

    async with session_factory() as db:
        db.add_all(
            [
                ConsentEvent(
                    profile_id=profile_id,
                    consent_type=ConsentType.USAGE_METRICS_PROCESSING,
                    action=ConsentAction.GRANTED,
                    notice_version=settings.usage_metrics_notice_version,
                    occurred_at=base_time + timedelta(seconds=index),
                )
                for index in range(153)
            ]
        )
        await db.commit()

    headers = authorization(token)

    first = await client.get(path, headers=headers)

    assert first.status_code == 200
    assert len(first.json()) == 50
    assert first.headers["X-Total-Count"] == "154"
    assert first.headers["X-Limit"] == "50"
    assert first.headers["X-Offset"] == "0"

    # Los 153 eventos sembrados más el reconocimiento de privacidad.
    seen = []

    for offset in (0, 50, 100, 150):
        page = await client.get(
            path,
            headers=headers,
            params={"offset": offset},
        )

        assert page.status_code == 200
        assert page.headers["X-Total-Count"] == "154"
        assert page.headers["X-Limit"] == "50"
        assert page.headers["X-Offset"] == str(offset)

        seen.extend(item["id"] for item in page.json())

    assert len(seen) == 154
    assert len(set(seen)) == 154

    too_large = await client.get(
        path,
        headers=headers,
        params={"limit": 101},
    )

    assert too_large.status_code == 422
