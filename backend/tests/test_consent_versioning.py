from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, call
from uuid import UUID

import httpx
import pytest
from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from pydantic import ValidationError
from sqlalchemy import create_engine, delete, func, select
from sqlalchemy.dialects import postgresql
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import Session

from app.api.dependencies import get_current_profile
from app.api.routes.privacy import router as privacy_router
from app.api.routes.sessions import router as sessions_router
from app.api.routes.usage import router as usage_router
from app.core.config import Settings, settings
from app.core.errors import AppError, app_error_handler, validation_error_handler
from app.core.security import generate_session_token, hash_session_token
from app.db.base import Base
from app.db.session import get_db
from app.domain.enums import ConsentAction, ConsentType
from app.models import (
    AnonymousProfile,
    AnonymousSession,
    ConsentEvent,
    InterventionPreference,
    UsageMetric,
)
from app.schemas.mvp import ConsentEventCreate
from app.services import consents, sessions
from app.services.consents import consent_is_active, current_notice_version, latest_consent_event
from tests.test_old_metrics import metric_payload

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
VERSION_FIELDS = [
    ("privacy_notice_version", "privacy-v1"),
    ("usage_metrics_notice_version", "consent-v1"),
    ("model_training_notice_version", "consent-v1"),
]
NOW = datetime.now(UTC)


def active_action(consent_type):
    return "acknowledged" if consent_type == ConsentType.PRIVACY_NOTICE else "granted"


def event_payload(consent_type, version=None, action=None):
    return {
        "consent_type": consent_type.value,
        "action": action or active_action(consent_type),
        "notice_version": version if version is not None else current_notice_version(consent_type),
        **(
            {"presented_notice_version": version or current_notice_version(consent_type)}
            if consent_type == ConsentType.WELLBEING_HISTORY and action != "revoked"
            else {}
        ),
    }


@pytest.fixture
async def consent_client(monkeypatch):
    for field, default in VERSION_FIELDS:
        monkeypatch.setattr(settings, field, default)
    clock = Mock(wraps=datetime)
    clock.now.return_value = NOW
    monkeypatch.setattr(consents, "datetime", clock)

    def initial_consent_event(**kwargs):
        return ConsentEvent(occurred_at=NOW, **kwargs)

    # Freeze the initial acknowledgment too, without manufacturing chronology.
    monkeypatch.setattr(sessions, "ConsentEvent", initial_consent_event)
    engine = create_engine("sqlite://")
    Base.metadata.create_all(engine)
    with Session(engine, expire_on_commit=False) as store:
        profile = AnonymousProfile(intervention_preference=InterventionPreference())
        token = generate_session_token()
        profile.sessions.append(AnonymousSession(token_hash=hash_session_token(token)))
        store.add(profile)
        store.commit()
        db = AsyncMock(spec=AsyncSession)
        db.add.side_effect = store.add
        db.scalar.side_effect = store.scalar
        db.scalars.side_effect = store.scalars
        db.get.side_effect = store.get
        db.flush.side_effect = store.flush
        db.commit.side_effect = store.commit
        db.refresh.side_effect = store.refresh
        db.rollback.side_effect = store.rollback

        def seed(consent_type, version, action=None, **changes):
            event = ConsentEvent(
                profile_id=changes.pop("profile_id", profile.id),
                consent_type=consent_type,
                action=action or active_action(consent_type),
                notice_version=version,
                occurred_at=changes.pop("occurred_at", NOW - timedelta(minutes=1)),
                **changes,
            )
            store.add(event)
            store.commit()
            return event

        test_app = FastAPI()
        for router in (privacy_router, sessions_router, usage_router):
            test_app.include_router(router, prefix="/api/v1")
        test_app.add_exception_handler(AppError, app_error_handler)
        test_app.add_exception_handler(RequestValidationError, validation_error_handler)
        test_app.dependency_overrides[get_db] = lambda: db
        test_app.dependency_overrides[get_current_profile] = lambda: profile
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=test_app),
            base_url="http://test",
            headers={"Authorization": f"Bearer {token}"},
        ) as client:
            yield SimpleNamespace(
                client=client,
                db=db,
                store=store,
                profile=profile,
                seed=seed,
                clock=clock,
            )
    engine.dispose()


def test_default_versions_match_existing_clients(monkeypatch) -> None:
    for field, _ in VERSION_FIELDS:
        monkeypatch.delenv(field.upper(), raising=False)
    configured = Settings(_env_file=None)
    assert {field: getattr(configured, field) for field, _ in VERSION_FIELDS} == dict(
        VERSION_FIELDS
    )


@pytest.mark.parametrize(("field", "default"), VERSION_FIELDS)
@pytest.mark.parametrize("value", ["", "x" * 31])
def test_version_configuration_rejects_invalid_lengths(monkeypatch, field, default, value) -> None:
    monkeypatch.setenv(field.upper(), value)
    with pytest.raises(ValidationError) as exc:
        Settings(_env_file=None)
    assert exc.value.errors()[0]["loc"] == (field,)


@pytest.mark.parametrize(("field", "default"), VERSION_FIELDS)
@pytest.mark.parametrize("value", ["x", "x" * 30, "01", "Aviso.Final"])
def test_version_configuration_preserves_opaque_identifiers(
    monkeypatch, field, default, value
) -> None:
    monkeypatch.setenv(field.upper(), value)
    assert getattr(Settings(_env_file=None), field) == value


@pytest.mark.parametrize(
    ("consent_type", "field"),
    [
        (ConsentType.PRIVACY_NOTICE, "privacy_notice_version"),
        (ConsentType.USAGE_METRICS_PROCESSING, "usage_metrics_notice_version"),
        (ConsentType.MODEL_TRAINING, "model_training_notice_version"),
    ],
)
def test_type_mapping_reads_its_own_configured_version(monkeypatch, consent_type, field) -> None:
    monkeypatch.setattr(settings, field, "opaque/Current-01")
    assert current_notice_version(consent_type) == "opaque/Current-01"


@pytest.mark.parametrize("consent_type", list(ConsentType))
@pytest.mark.parametrize("current", [False, True])
@pytest.mark.parametrize("action", list(ConsentAction))
async def test_activity_requires_current_version_and_the_correct_action(
    consent_client, consent_type, current, action
) -> None:
    h = consent_client
    version = current_notice_version(consent_type) if current else "previous-notice"
    h.seed(consent_type, version, action=action)

    active = await consent_is_active(h.db, h.profile.id, consent_type)
    expected = current and action.value == active_action(consent_type)
    assert active is expected
    response = await h.client.get("/api/v1/privacy/consents")
    assert response.status_code == 200
    state = next(item for item in response.json() if item["consent_type"] == consent_type.value)
    assert state["is_current"] is current
    assert state["is_active"] is expected
    assert state["notice_version"] == version
    assert state["required_notice_version"] == current_notice_version(consent_type)
    assert state["last_action"] == action.value


@pytest.mark.parametrize("consent_type", list(ConsentType))
@pytest.mark.parametrize("version", ["previous-v0", "future-v99", "unknown", "Consent-v1"])
async def test_non_current_grant_or_acknowledgment_is_409_without_writes(
    consent_client, consent_type, version
) -> None:
    h = consent_client
    original = h.seed(consent_type, current_notice_version(consent_type))
    original_values = (original.id, original.action, original.notice_version, original.occurred_at)
    response = await h.client.post(
        "/api/v1/privacy/consent-events", json=event_payload(consent_type, version)
    )

    assert response.status_code == 409
    assert response.json() == VERSION_ERROR
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()
    h.db.refresh.assert_not_awaited()
    h.db.scalar.assert_not_awaited()
    assert h.store.scalar(select(func.count(ConsentEvent.id))) == 1
    assert (original.id, original.action, original.notice_version, original.occurred_at) == (
        original_values
    )


@pytest.mark.parametrize("consent_type", list(ConsentType))
async def test_current_event_is_created_in_the_service(consent_client, consent_type) -> None:
    h = consent_client
    payload = event_payload(consent_type)
    response = await h.client.post("/api/v1/privacy/consent-events", json=payload)

    assert response.status_code == 201
    body = response.json()
    expected = {key: value for key, value in payload.items() if key != "presented_notice_version"}
    assert {key: body[key] for key in expected} == expected
    assert "presented_notice_version" not in body
    stored = h.store.get(ConsentEvent, UUID(body["id"]))
    assert stored is not None
    assert stored.profile_id == h.profile.id
    h.db.add.assert_called_once_with(stored)
    h.db.commit.assert_awaited_once()
    h.db.refresh.assert_awaited_once_with(stored)


@pytest.mark.parametrize(
    "consent_type", [ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING]
)
@pytest.mark.parametrize("current", [False, True])
async def test_revocation_is_accepted_and_disables_the_whole_type(
    consent_client, consent_type, current
) -> None:
    h = consent_client
    grant = h.seed(consent_type, current_notice_version(consent_type))
    assert await consent_is_active(h.db, h.profile.id, consent_type) is True
    version = current_notice_version(consent_type) if current else "previous-v0"
    response = await h.client.post(
        "/api/v1/privacy/consent-events", json=event_payload(consent_type, version, "revoked")
    )

    assert response.status_code == 201
    assert response.json()["notice_version"] == version
    assert await consent_is_active(h.db, h.profile.id, consent_type) is False
    states = (await h.client.get("/api/v1/privacy/consents")).json()
    state = next(item for item in states if item["consent_type"] == consent_type.value)
    assert state["is_current"] is current
    assert state["is_active"] is False
    assert h.store.scalar(select(func.count(ConsentEvent.id))) == 2
    assert grant.action == ConsentAction.GRANTED
    assert grant.notice_version == current_notice_version(consent_type)


@pytest.mark.parametrize("action", ["granted", "revoked"])
async def test_empty_version_remains_422_even_for_revocation(consent_client, action) -> None:
    h = consent_client
    response = await h.client.post(
        "/api/v1/privacy/consent-events",
        json=event_payload(ConsentType.USAGE_METRICS_PROCESSING, "", action),
    )
    assert response.status_code == 422
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()


async def test_states_without_events_include_required_versions(consent_client) -> None:
    h = consent_client
    response = await h.client.get("/api/v1/privacy/consents")
    assert response.status_code == 200
    assert response.json() == [
        {
            "consent_type": consent_type.value,
            "is_active": False,
            "last_action": None,
            "notice_version": None,
            "occurred_at": None,
            "required_notice_version": current_notice_version(consent_type),
            "is_current": False,
        }
        for consent_type in ConsentType
    ]
    h.db.scalars.assert_awaited_once()
    h.db.scalar.assert_not_awaited()
    h.db.execute.assert_not_awaited()


async def test_states_fetch_only_latest_event_per_type_in_one_query(consent_client) -> None:
    h = consent_client
    other = AnonymousProfile()
    h.store.add(other)
    h.store.commit()
    expected = []
    for index, consent_type in enumerate(ConsentType):
        version = current_notice_version(consent_type)
        h.seed(consent_type, version, id=UUID(int=100 + index))
        h.seed(consent_type, version, id=UUID(int=10 + index), occurred_at=NOW)
        is_revoked = consent_type == ConsentType.USAGE_METRICS_PROCESSING
        expected.append(
            h.seed(
                consent_type,
                "previous-v0" if is_revoked else version,
                action=ConsentAction.REVOKED if is_revoked else active_action(consent_type),
                id=UUID(int=20 + index),
                occurred_at=NOW,
            )
        )
        h.seed(
            consent_type,
            version,
            profile_id=other.id,
            id=UUID(int=200 + index),
            occurred_at=NOW + timedelta(minutes=1),
        )

    selected = []

    def scalars(statement):
        rows = list(h.store.scalars(statement))
        selected.extend(rows)
        return rows

    h.db.scalars.side_effect = scalars
    response = await h.client.get("/api/v1/privacy/consents")

    assert response.status_code == 200
    h.db.scalars.assert_awaited_once()
    h.db.scalar.assert_not_awaited()
    h.db.execute.assert_not_awaited()
    assert len(selected) == len(ConsentType)
    assert {event.id for event in selected} == {event.id for event in expected}
    body = response.json()
    assert [state["consent_type"] for state in body] == [item.value for item in ConsentType]
    for state, event in zip(body, expected, strict=True):
        current = event.notice_version == current_notice_version(event.consent_type)
        assert state["last_action"] == event.action
        assert state["notice_version"] == event.notice_version
        assert as_utc(state["occurred_at"]) == as_utc(event.occurred_at)
        assert state["required_notice_version"] == current_notice_version(event.consent_type)
        assert state["is_current"] is current
        assert state["is_active"] is (current and event.action != ConsentAction.REVOKED)


@pytest.mark.parametrize(
    ("consent_type", "version_field"),
    [
        (ConsentType.USAGE_METRICS_PROCESSING, "usage_metrics_notice_version"),
        (ConsentType.MODEL_TRAINING, "model_training_notice_version"),
    ],
)
async def test_state_query_observes_notice_changes_reconsent_and_revocation(
    consent_client, monkeypatch, consent_type, version_field
) -> None:
    h = consent_client
    original_version = current_notice_version(consent_type)
    h.seed(consent_type, original_version)

    async def read_state():
        previous_count = h.db.scalars.await_count
        previous_scalar_count = h.db.scalar.await_count
        response = await h.client.get("/api/v1/privacy/consents")
        assert response.status_code == 200
        assert h.db.scalars.await_count == previous_count + 1
        assert h.db.scalar.await_count == previous_scalar_count
        return next(state for state in response.json() if state["consent_type"] == consent_type)

    assert (await read_state())["is_active"] is True
    monkeypatch.setattr(settings, version_field, "next-notice")
    outdated = await read_state()
    assert outdated["is_active"] is False
    assert outdated["is_current"] is False
    assert outdated["notice_version"] == original_version
    assert outdated["required_notice_version"] == "next-notice"
    grant = await h.client.post("/api/v1/privacy/consent-events", json=event_payload(consent_type))
    assert grant.status_code == 201
    current = await read_state()
    assert current["is_active"] is True
    assert current["is_current"] is True
    assert current["notice_version"] == "next-notice"
    revoke = await h.client.post(
        "/api/v1/privacy/consent-events",
        json=event_payload(consent_type, original_version, "revoked"),
    )
    assert revoke.status_code == 201
    revoked = await read_state()
    assert revoked["is_active"] is False
    assert revoked["is_current"] is False
    assert revoked["last_action"] == "revoked"
    assert revoked["notice_version"] == original_version
    assert h.db.scalars.await_count == 4


async def test_training_consent_is_independent_from_metric_consent(
    consent_client, monkeypatch
) -> None:
    h = consent_client
    h.seed(ConsentType.MODEL_TRAINING, settings.model_training_notice_version)
    assert await consent_is_active(h.db, h.profile.id, ConsentType.MODEL_TRAINING) is True
    assert (
        await consent_is_active(h.db, h.profile.id, ConsentType.USAGE_METRICS_PROCESSING) is False
    )
    response = await h.client.post("/api/v1/usage-metrics", json=metric_payload(NOW))
    assert response.status_code == 403
    assert response.json() == USAGE_ERROR
    h.seed(ConsentType.USAGE_METRICS_PROCESSING, settings.usage_metrics_notice_version)
    monkeypatch.setattr(settings, "model_training_notice_version", "training-next")
    assert await consent_is_active(h.db, h.profile.id, ConsentType.MODEL_TRAINING) is False
    assert await consent_is_active(h.db, h.profile.id, ConsentType.USAGE_METRICS_PROCESSING) is True


@pytest.mark.parametrize("old_metric", [False, True])
async def test_version_change_revocation_and_reconsent_control_metric_processing(
    consent_client, monkeypatch, old_metric
) -> None:
    h = consent_client
    original = h.seed(ConsentType.USAGE_METRICS_PROCESSING, settings.usage_metrics_notice_version)
    monkeypatch.setattr(settings, "usage_metrics_notice_version", "metrics-new")
    end = NOW - timedelta(hours=1) if old_metric else NOW
    payload = metric_payload(end)
    rejected = await h.client.post("/api/v1/usage-metrics", json=payload)
    assert rejected.status_code == 403
    assert rejected.json() == USAGE_ERROR
    assert h.store.scalar(select(func.count(UsageMetric.id))) == 0
    h.db.add.assert_not_called()

    current_grant = event_payload(ConsentType.USAGE_METRICS_PROCESSING)
    assert (
        await h.client.post("/api/v1/privacy/consent-events", json=current_grant)
    ).status_code == 201
    accepted = await h.client.post("/api/v1/usage-metrics", json=payload)
    assert accepted.status_code == 201
    old_revocation = event_payload(
        ConsentType.USAGE_METRICS_PROCESSING, original.notice_version, "revoked"
    )
    assert (
        await h.client.post("/api/v1/privacy/consent-events", json=old_revocation)
    ).status_code == 201
    assert (await h.client.post("/api/v1/usage-metrics", json=payload)).status_code == 403
    assert (
        await h.client.post("/api/v1/privacy/consent-events", json=current_grant)
    ).status_code == 201
    replay = await h.client.post("/api/v1/usage-metrics", json=payload)
    assert replay.status_code == 200, [
        (event.id, event.action, event.notice_version, event.occurred_at)
        for event in h.store.scalars(
            select(ConsentEvent).order_by(ConsentEvent.occurred_at.desc(), ConsentEvent.id.desc())
        )
    ]
    assert replay.json() == {**accepted.json(), "replayed": True}
    assert original.notice_version == "consent-v1"
    assert original.action == ConsentAction.GRANTED


async def test_latest_event_and_history_are_ordered_across_versions(consent_client) -> None:
    h = consent_client

    h.seed(
        ConsentType.USAGE_METRICS_PROCESSING,
        settings.usage_metrics_notice_version,
        id=UUID(int=1),
        occurred_at=NOW,
    )

    latest = h.seed(
        ConsentType.USAGE_METRICS_PROCESSING,
        "previous-v0",
        action=ConsentAction.REVOKED,
        id=UUID(int=2),
        occurred_at=NOW,
    )

    newest = h.seed(
        ConsentType.MODEL_TRAINING,
        "training-historical",
        id=UUID(int=3),
        occurred_at=NOW + timedelta(seconds=1),
    )

    # Verificar la consulta del último consentimiento.
    result = await latest_consent_event(
        h.db,
        h.profile.id,
        ConsentType.USAGE_METRICS_PROCESSING,
    )

    assert result is latest

    query = h.db.scalar.await_args.args[0].compile(dialect=postgresql.dialect())

    assert query.params == {
        "profile_id_1": h.profile.id,
        "consent_type_1": ConsentType.USAGE_METRICS_PROCESSING,
        "param_1": 1,
    }

    assert "ORDER BY consent_events.occurred_at DESC, consent_events.id DESC" in str(query)
    assert "notice_version =" not in str(query)

    assert (
        await consent_is_active(
            h.db,
            h.profile.id,
            ConsentType.USAGE_METRICS_PROCESSING,
        )
        is False
    )

    # P-10: verificar el historial con paginación predeterminada.
    history = await h.client.get("/api/v1/privacy/consent-events")

    assert history.status_code == 200
    assert [item["id"] for item in history.json()] == [
        str(newest.id),
        str(latest.id),
        str(UUID(int=1)),
    ]

    assert h.db.scalars.await_count == 1

    query = h.db.scalars.await_args.args[0].compile(dialect=postgresql.dialect())

    assert query.params["profile_id_1"] == h.profile.id
    assert "LIMIT" in str(query)
    assert "OFFSET" in str(query)

    assert history.headers["X-Total-Count"] == "3"
    assert history.headers["X-Limit"] == "50"
    assert history.headers["X-Offset"] == "0"

    assert "ORDER BY consent_events.occurred_at DESC, consent_events.id DESC" in str(query)


async def test_other_profile_events_cannot_authorize_or_appear_in_history(consent_client) -> None:
    h = consent_client
    other = AnonymousProfile()
    h.store.add(other)
    h.store.commit()
    h.seed(
        ConsentType.USAGE_METRICS_PROCESSING,
        settings.usage_metrics_notice_version,
        profile_id=other.id,
    )
    assert (
        await consent_is_active(h.db, h.profile.id, ConsentType.USAGE_METRICS_PROCESSING) is False
    )
    assert (await h.client.get("/api/v1/privacy/consent-events")).json() == []
    states = await h.client.get("/api/v1/privacy/consents")
    assert states.status_code == 200
    for state in states.json():
        assert state["is_active"] is False
        assert state["last_action"] is None
        assert state["notice_version"] is None
        assert state["occurred_at"] is None
    response = await h.client.post("/api/v1/usage-metrics", json=metric_payload(NOW))
    assert response.status_code == 403
    assert response.json() == USAGE_ERROR


async def test_valid_anonymous_session_returns_201_and_current_acknowledgment(
    consent_client,
) -> None:
    h = consent_client
    response = await h.client.post(
        "/api/v1/sessions/anonymous",
        json={
            "privacy_notice_acknowledged": True,
            "privacy_notice_version": settings.privacy_notice_version,
            "client_session_token": generate_session_token(),
        },
    )

    assert response.status_code == 201
    profile_id = UUID(response.json()["profile_id"])
    acknowledgment = h.store.scalar(
        select(ConsentEvent).where(ConsentEvent.profile_id == profile_id)
    )
    assert acknowledgment is not None
    assert acknowledgment.action == ConsentAction.ACKNOWLEDGED
    assert acknowledgment.notice_version == settings.privacy_notice_version
    assert await consent_is_active(h.db, profile_id, ConsentType.PRIVACY_NOTICE) is True
    h.db.add.assert_called_once()
    h.db.commit.assert_awaited_once()


@pytest.mark.parametrize("version", ["privacy-v0", "privacy-v99", "Privacy-v1"])
async def test_wrong_session_version_rejects_before_token_or_entity_creation(
    consent_client, monkeypatch, version
) -> None:
    h = consent_client
    constructors = []
    for name in ("AnonymousProfile", "AnonymousSession", "ConsentEvent", "InterventionPreference"):
        constructor = Mock()
        monkeypatch.setattr(sessions, name, constructor)
        constructors.append(constructor)
    response = await h.client.post(
        "/api/v1/sessions/anonymous",
        json={
            "privacy_notice_acknowledged": True,
            "privacy_notice_version": version,
            "client_session_token": generate_session_token(),
        },
    )

    assert response.status_code == 409
    assert response.json() == VERSION_ERROR
    for constructor in constructors:
        constructor.assert_not_called()
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()
    h.db.refresh.assert_not_awaited()
    h.db.scalar.assert_not_awaited()
    assert h.store.scalar(select(func.count(AnonymousProfile.id))) == 1
    assert h.store.scalar(select(func.count(ConsentEvent.id))) == 0


@pytest.mark.parametrize("submitted", ["1", "01 ", "01.0"])
async def test_notice_comparison_is_exact_without_numeric_or_whitespace_normalization(
    consent_client, monkeypatch, submitted
) -> None:
    h = consent_client
    monkeypatch.setattr(settings, "usage_metrics_notice_version", "01")
    rejected = await h.client.post(
        "/api/v1/privacy/consent-events",
        json=event_payload(ConsentType.USAGE_METRICS_PROCESSING, submitted),
    )
    assert rejected.status_code == 409
    assert rejected.json() == VERSION_ERROR
    accepted = await h.client.post(
        "/api/v1/privacy/consent-events",
        json=event_payload(ConsentType.USAGE_METRICS_PROCESSING, "01"),
    )
    assert accepted.status_code == 201
    assert accepted.json()["notice_version"] == "01"


def as_utc(value):
    if isinstance(value, str):
        value = datetime.fromisoformat(value)
    return value.replace(tzinfo=UTC) if value.tzinfo is None else value.astimezone(UTC)


@pytest.mark.parametrize("version", [None, "previous-v0"])
async def test_frozen_clock_revocation_wins_even_with_smaller_uuid(consent_client, version) -> None:
    h = consent_client
    ids = iter([UUID(int=100), UUID(int=1)])

    def add(event):
        event.id = next(ids)
        h.store.add(event)

    h.db.add.side_effect = add
    consent_type = ConsentType.USAGE_METRICS_PROCESSING
    grant = await h.client.post("/api/v1/privacy/consent-events", json=event_payload(consent_type))
    revoke = await h.client.post(
        "/api/v1/privacy/consent-events", json=event_payload(consent_type, version, "revoked")
    )
    assert grant.status_code == revoke.status_code == 201
    assert UUID(revoke.json()["id"]) < UUID(grant.json()["id"])
    grant_at, revoke_at = (as_utc(response.json()["occurred_at"]) for response in (grant, revoke))
    assert grant_at == NOW
    assert revoke_at == grant_at + timedelta(microseconds=1)
    latest = await latest_consent_event(h.db, h.profile.id, consent_type)
    assert latest.id == UUID(revoke.json()["id"])
    assert latest.notice_version == (version or current_notice_version(consent_type))
    assert await consent_is_active(h.db, h.profile.id, consent_type) is False
    assert h.store.scalar(select(func.count(ConsentEvent.id))) == 2
    assert h.clock.now.call_args_list == [call(UTC), call(UTC)]


async def test_frozen_clock_reconsent_restores_activity_with_three_increasing_timestamps(
    consent_client,
) -> None:
    h = consent_client
    consent_type = ConsentType.USAGE_METRICS_PROCESSING
    events = []
    for action in ("granted", "revoked", "granted"):
        response = await h.client.post(
            "/api/v1/privacy/consent-events", json=event_payload(consent_type, action=action)
        )
        assert response.status_code == 201
        events.append(response.json())
        assert await consent_is_active(h.db, h.profile.id, consent_type) is (action == "granted")
    instants = [as_utc(event["occurred_at"]) for event in events]
    assert instants == [NOW + timedelta(microseconds=i) for i in range(3)]
    assert instants[0] < instants[1] < instants[2]
    assert (await h.client.get("/api/v1/privacy/consent-events")).json() == events[::-1]


@pytest.mark.parametrize("previous", [NOW, NOW + timedelta(days=1)])
@pytest.mark.parametrize("naive", [False, True])
async def test_repeated_or_backward_clock_handles_aware_and_sqlite_naive_dates(
    consent_client, previous, naive
) -> None:
    h = consent_client
    consent_type = ConsentType.MODEL_TRAINING
    grant = h.seed(consent_type, current_notice_version(consent_type), occurred_at=previous)
    grant.occurred_at = previous.replace(tzinfo=None) if naive else previous

    def add(event):
        assert event.occurred_at.tzinfo == UTC
        h.store.add(event)

    h.db.add.side_effect = add
    response = await h.client.post(
        "/api/v1/privacy/consent-events", json=event_payload(consent_type, action="revoked")
    )
    assert response.status_code == 201
    assert as_utc(response.json()["occurred_at"]) == previous + timedelta(microseconds=1)
    inserted = h.db.add.call_args.args[0]
    # The service constructs an aware UTC datetime even when SQLite refresh strips tzinfo.
    assert h.clock.now.call_count == 1
    assert await consent_is_active(h.db, h.profile.id, consent_type) is False
    assert inserted.action == ConsentAction.REVOKED


async def test_frozen_clock_histories_are_separate_per_profile_and_type(consent_client) -> None:
    h = consent_client
    training_type = ConsentType.MODEL_TRAINING
    metrics_type = ConsentType.USAGE_METRICS_PROCESSING
    training_at = NOW + timedelta(days=1)
    h.seed(training_type, current_notice_version(training_type), occurred_at=training_at)
    other = AnonymousProfile()
    h.store.add(other)
    h.store.commit()
    h.seed(
        metrics_type,
        current_notice_version(metrics_type),
        profile_id=other.id,
        occurred_at=NOW + timedelta(days=2),
    )
    usage = await h.client.post("/api/v1/privacy/consent-events", json=event_payload(metrics_type))
    training = await h.client.post(
        "/api/v1/privacy/consent-events", json=event_payload(training_type, action="revoked")
    )
    assert usage.status_code == training.status_code == 201
    assert as_utc(usage.json()["occurred_at"]) == NOW
    assert as_utc(training.json()["occurred_at"]) == training_at + timedelta(microseconds=1)
    assert await consent_is_active(h.db, h.profile.id, metrics_type) is True
    assert await consent_is_active(h.db, h.profile.id, training_type) is False
    assert as_utc((await latest_consent_event(h.db, other.id, metrics_type)).occurred_at) == (
        NOW + timedelta(days=2)
    )


async def test_profile_deleted_after_authentication_returns_404_without_writes(consent_client):
    h = consent_client
    # Authentication still returns the earlier profile object, but its DB row is gone.
    h.store.execute(delete(AnonymousProfile).where(AnonymousProfile.id == h.profile.id))
    h.store.commit()
    response = await h.client.post(
        "/api/v1/privacy/consent-events", json=event_payload(ConsentType.MODEL_TRAINING)
    )
    assert response.status_code == 404
    assert response.json() == {"error": {"code": "not_found", "message": "Profile was not found"}}
    h.db.scalar.assert_awaited_once()
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()
    h.db.refresh.assert_not_awaited()
    h.clock.now.assert_not_called()
    assert h.store.scalar(select(func.count(ConsentEvent.id))) == 0


async def test_validation_lock_history_insert_commit_order_and_postgresql_sql(
    consent_client, monkeypatch
) -> None:
    h = consent_client
    steps = []
    validate = consents.validate_notice_version

    def validate_version(*args):
        steps.append("validation")
        validate(*args)

    def scalar(statement):
        compiled = statement.compile(dialect=postgresql.dialect())
        sql = str(compiled)
        if sql.endswith("FOR UPDATE"):
            steps.append("lock")
            assert "WHERE anonymous_profiles.id =" in sql
            assert compiled.params == {"id_1": h.profile.id}
        else:
            steps.append("latest")
            assert "ORDER BY consent_events.occurred_at DESC, consent_events.id DESC" in sql
            assert compiled.params == {
                "profile_id_1": h.profile.id,
                "consent_type_1": ConsentType.MODEL_TRAINING,
                "param_1": 1,
            }
        return h.store.scalar(statement)

    def now(zone):
        steps.append("clock")
        assert zone == UTC
        return NOW

    def add(event):
        steps.append("insert")
        assert event.occurred_at == NOW
        assert event.occurred_at.tzinfo == UTC
        h.store.add(event)

    def commit():
        steps.append("commit")
        h.store.commit()

    def refresh(event):
        steps.append("refresh")
        h.store.refresh(event)

    monkeypatch.setattr(consents, "validate_notice_version", validate_version)
    h.db.scalar.side_effect = scalar
    h.clock.now.side_effect = now
    h.db.add.side_effect = add
    h.db.commit.side_effect = commit
    h.db.refresh.side_effect = refresh
    response = await h.client.post(
        "/api/v1/privacy/consent-events", json=event_payload(ConsentType.MODEL_TRAINING)
    )
    assert response.status_code == 201
    assert steps == ["validation", "lock", "latest", "clock", "insert", "commit", "refresh"]
    h.db.rollback.assert_not_awaited()
    h.db.flush.assert_not_awaited()


async def test_later_privacy_event_detects_initial_session_acknowledgment(consent_client):
    h = consent_client
    response = await h.client.post(
        "/api/v1/sessions/anonymous",
        json={
            "privacy_notice_acknowledged": True,
            "privacy_notice_version": settings.privacy_notice_version,
            "client_session_token": generate_session_token(),
        },
    )
    assert response.status_code == 201
    profile_id = UUID(response.json()["profile_id"])
    initial = await latest_consent_event(h.db, profile_id, ConsentType.PRIVACY_NOTICE)
    initial_at = as_utc(initial.occurred_at)
    later = await consents.record_consent_event(
        h.db, profile_id, ConsentEventCreate(**event_payload(ConsentType.PRIVACY_NOTICE))
    )
    assert as_utc(later.occurred_at) == initial_at + timedelta(microseconds=1)
    assert (await latest_consent_event(h.db, profile_id, ConsentType.PRIVACY_NOTICE)).id == later.id
    assert (
        h.store.scalar(
            select(func.count(ConsentEvent.id)).where(ConsentEvent.profile_id == profile_id)
        )
        == 2
    )
