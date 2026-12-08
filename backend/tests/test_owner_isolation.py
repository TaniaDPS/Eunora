from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import AsyncMock
from uuid import uuid4

import httpx
import pytest
from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from sqlalchemy import create_engine, delete, event, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import Session

from app.api.router import api_router
from app.core.config import settings
from app.core.errors import AppError, app_error_handler, validation_error_handler
from app.core.security import generate_session_token, hash_session_token
from app.db.base import Base
from app.db.session import get_db
from app.domain.enums import (
    ConsentAction,
    ConsentType,
    DetectionContextType,
    FocusOutcome,
    InterventionStatus,
)
from app.models import (
    AnonymousProfile,
    AnonymousSession,
    ConsentEvent,
    DeletionReceipt,
    FocusSession,
    Intention,
    Intervention,
    InterventionFeedback,
    InterventionPreference,
    InterventionResponseEvent,
    UsageMetric,
)

NOW = datetime.now(UTC)
VERSION = "categories-provisional-v1"
PROTECTED_OPERATIONS = [
    ("POST", "/auth/register", "account"),
    ("GET", "/auth/me", None),
    ("GET", "/auth/email-verification/status", None),
    ("POST", "/auth/email-verification/request", "email_code_request"),
    ("POST", "/auth/email-verification/confirm", "email_code_confirm"),
    ("GET", "/catalog/labels", None),
    ("POST", "/support/context", "support"),
    ("GET", "/analytics/report", None),
    ("PUT", "/wellbeing-check-ins/{check_in_id}", "wellbeing"),
    ("GET", "/wellbeing-check-ins/{check_in_id}", None),
    ("GET", "/wellbeing-check-ins", None),
    ("GET", "/wellbeing-check-ins/export", None),
    ("DELETE", "/wellbeing-check-ins/{check_in_id}", None),
    ("PUT", "/exercise-executions/{execution_id}", None),
    ("PATCH", "/exercise-executions/{execution_id}/finish", None),
    ("GET", "/exercise-executions/{execution_id}", None),
    ("GET", "/exercise-executions", None),
    ("POST", "/personal-messages", "personal_message"),
    ("GET", "/personal-messages", None),
    ("GET", "/personal-messages/{message_id}", None),
    ("PATCH", "/personal-messages/{message_id}", "personal_message"),
    ("DELETE", "/personal-messages/{message_id}", None),
    ("GET", "/agenda/conflicts", None),
    ("POST", "/agenda/replanning/preview", "agenda_plan"),
    ("POST", "/agenda/replanning/apply", "agenda_apply"),
    ("POST", "/agenda/items", "agenda"),
    ("POST", "/agenda/items/{agenda_item_id}/replace", "agenda_replace"),
    ("GET", "/agenda/items", None),
    ("GET", "/agenda/items/{agenda_item_id}", None),
    ("PATCH", "/agenda/items/{agenda_item_id}", "agenda_patch"),
    ("DELETE", "/agenda/items/{agenda_item_id}", None),
    ("GET", "/agenda/day", None),
    ("GET", "/agenda/range", None),
    ("GET", "/agenda/unscheduled", None),
    ("POST", "/goals", "goal"),
    ("GET", "/goals", None),
    ("GET", "/goals/{goal_id}", None),
    ("PATCH", "/goals/{goal_id}", "goal_patch"),
    ("DELETE", "/goals/{goal_id}", None),
    ("POST", "/goals/{goal_id}/tasks", "goal_task"),
    ("GET", "/goals/{goal_id}/tasks", None),
    ("GET", "/goals/{goal_id}/tasks/{task_id}", None),
    ("PATCH", "/goals/{goal_id}/tasks/{task_id}", "goal_patch"),
    ("DELETE", "/goals/{goal_id}/tasks/{task_id}", None),
    ("GET", "/sessions/me", None),
    ("POST", "/sessions/me/rotate", None),
    ("DELETE", "/sessions/me", None),
    ("GET", "/profiles/me", None),
    ("GET", "/profiles/me/export", None),
    ("PUT", "/profiles/me/improvement-areas", "areas"),
    ("PUT", "/profiles/me/display-name", "display_name"),
    ("DELETE", "/profiles/me", None),
    ("GET", "/profiles/me/intervention-preferences", None),
    ("PUT", "/profiles/me/intervention-preferences", "preferences"),
    ("PATCH", "/profiles/me/intervention-preferences", "preferences"),
    ("POST", "/intentions", "intention"),
    ("GET", "/intentions", None),
    ("GET", "/intentions/{intention_id}", None),
    ("PATCH", "/intentions/{intention_id}", "intention_update"),
    ("POST", "/focus-sessions", "focus"),
    ("GET", "/focus-sessions", None),
    ("GET", "/focus-sessions/{focus_session_id}", None),
    ("GET", "/focus-sessions/{focus_session_id}/events", None),
    ("POST", "/focus-sessions/{focus_session_id}/events", "focus_event"),
    ("PATCH", "/focus-sessions/{focus_session_id}/finish", "finish"),
    ("POST", "/usage-metrics", "metric"),
    ("GET", "/usage-metrics", None),
    ("GET", "/interventions", None),
    ("POST", "/interventions/requested", "requested_intervention"),
    ("GET", "/interventions/{intervention_id}", None),
    ("GET", "/interventions/{intervention_id}/feedback", None),
    ("POST", "/interventions/{intervention_id}/responses", "response"),
    ("GET", "/interventions/{intervention_id}/responses", None),
    ("PUT", "/interventions/{intervention_id}/feedback", "feedback"),
    ("POST", "/privacy/consent-events", "consent"),
    ("GET", "/privacy/consent-events", None),
    ("GET", "/privacy/consents", None),
    ("GET", "/summaries/weekly", None),
    ("GET", "/exercises", None),
    ("GET", "/focus-sessions/active", None),
    ("POST", "/guiding-intentions", "guiding"),
    ("GET", "/guiding-intentions", None),
    ("GET", "/guiding-intentions/current", None),
    ("POST", "/habits", "habit"),
    ("GET", "/habits", None),
    ("GET", "/habits/daily-summary", None),
    ("GET", "/habits/{habit_id}", None),
    ("PATCH", "/habits/{habit_id}", "habit_patch"),
    ("DELETE", "/habits/{habit_id}", None),
    ("POST", "/habits/{habit_id}/completions", "habit_completion"),
    ("GET", "/habits/{habit_id}/completions", None),
    ("DELETE", "/habits/{habit_id}/completions/{completed_on}", None),
]


def payload(kind):
    return {
        "requested_intervention": {
            "client_request_id": str(uuid4()),
            "statement_key": "eunora.social_media.mindful_use.v1",
        },
        "display_name": {"display_name": "Apodo"},
        "account": {"email": "persona@example.org", "password": "Una clave privada de 16"},
        "email_code_request": {"email": "persona@example.org"},
        "email_code_confirm": {"email": "persona@example.org", "code": "123456"},
        "support": {"trigger": "start"},
        "wellbeing": {
            "recorded_at": NOW.isoformat(),
            "consent_event_at": NOW.isoformat(),
            "consent_notice_version": settings.wellbeing_notice_version,
            "time_zone": "UTC",
            "mood": 3,
            "energy": 4,
        },
        "personal_message": {"content": "My personal reminder", "triggers": ["intervention"]},
        "agenda_plan": {
            "date": "2030-01-02",
            "time_zone": "UTC",
            "movable_item_ids": [str(uuid4())],
            "window_start": "08:00:00",
            "window_end": "18:00:00",
        },
        "agenda_apply": {"client_application_id": str(uuid4()), "proposal": {}},
        "agenda": {
            "client_agenda_item_id": str(uuid4()),
            "source_kind": "personal_activity",
            "label_kind": "custom_local",
            "scheduled_date": "2026-11-02",
            "time_zone": "UTC",
        },
        "agenda_patch": {"position": 1},
        "agenda_replace": {
            "client_agenda_item_id": str(uuid4()),
            "source_kind": "goal_task",
            "goal_task_id": str(uuid4()),
            "scheduled_date": "2026-11-02",
            "time_zone": "UTC",
            "expected_updated_at": NOW.isoformat(),
        },
        "goal": {"client_goal_id": str(uuid4()), "label_kind": "custom_local"},
        "goal_task": {"client_task_id": str(uuid4()), "label_kind": "custom_local"},
        "goal_patch": {"is_completed": True},
        "habit": {
            "client_habit_id": str(uuid4()),
            "label_kind": "custom_local",
            "frequency_type": "daily",
            "time_zone": "America/Santiago",
        },
        "habit_patch": {"is_active": False},
        "habit_completion": {
            "client_completion_id": str(uuid4()),
            "completed_on": NOW.date().isoformat(),
        },
        "guiding": {
            "client_guiding_intention_id": str(uuid4()),
            "area": "rest",
            "statement_kind": "custom_local",
            "suggestion_frequency": "calm",
        },
        "areas": {"improvement_areas": ["presence"]},
        "preferences": {"time_zone": "UTC", "max_per_24_hours": 0},
        "intention": {
            "category": "study",
            "category_taxonomy_version": VERSION,
            "starts_at": (NOW - timedelta(hours=1)).isoformat(),
            "ends_at": (NOW + timedelta(hours=1)).isoformat(),
        },
        "intention_update": {"category": "rest", "category_taxonomy_version": VERSION},
        "focus_event": {"client_event_id": str(uuid4()), "action": "pause"},
        "focus": {
            "client_focus_id": str(uuid4()),
            "category": "study",
            "category_taxonomy_version": VERSION,
            "planned_duration_seconds": 1_800,
        },
        "finish": {"outcome": "completed"},
        "metric": {
            "client_metric_id": str(uuid4()),
            "observed_category": "social",
            "category_taxonomy_version": VERSION,
            "window_start": (NOW - timedelta(minutes=10)).isoformat(),
            "window_end": NOW.isoformat(),
            "observed_duration_seconds": 60,
            "opening_count": 0,
        },
        "response": {
            "client_response_id": str(uuid4()),
            "action": "accepted",
        },
        "feedback": {"rating": "useful", "false_positive": False},
        "consent": {
            "consent_type": "usage_metrics_processing",
            "action": "granted",
            "notice_version": settings.usage_metrics_notice_version,
        },
        "anonymous": {
            "privacy_notice_acknowledged": True,
            "privacy_notice_version": settings.privacy_notice_version,
        },
    }.get(kind)


def seed_owner(store, index):
    token = generate_session_token()
    profile = AnonymousProfile(
        id=uuid4(),
        improvement_areas=["focus" if index == 0 else "rest"],
        intervention_preference=InterventionPreference(time_zone="UTC", max_per_24_hours=index + 1),
    )
    store.add(profile)
    store.flush()
    session = AnonymousSession(profile_id=profile.id, token_hash=hash_session_token(token))
    intention = Intention(
        id=uuid4(),
        profile_id=profile.id,
        category="study" if index == 0 else "work",
        category_taxonomy_version=VERSION,
        starts_at=NOW - timedelta(hours=1),
        ends_at=NOW + timedelta(hours=1),
    )
    store.add_all([session, intention])
    store.flush()
    focus = FocusSession(
        id=uuid4(),
        profile_id=profile.id,
        intention_id=intention.id,
        category=intention.category,
        category_taxonomy_version=VERSION,
        planned_duration_seconds=1_800,
        started_at=NOW - timedelta(hours=1),
        ended_at=NOW - timedelta(minutes=30),
        outcome=FocusOutcome.COMPLETED,
    )
    metric = UsageMetric(
        id=uuid4(),
        profile_id=profile.id,
        client_metric_id=uuid4(),
        intention_id=intention.id,
        context_type=DetectionContextType.INTENTION,
        declared_category=intention.category,
        observed_category="social",
        category_taxonomy_version=VERSION,
        window_start=NOW - timedelta(minutes=30),
        window_end=NOW - timedelta(minutes=20),
        window_duration_seconds=600,
        observed_duration_seconds=120 if index == 0 else 420,
        planned_duration_seconds=7_200,
        opening_count=4,
        payload_fingerprint="0" * 64,
        strategy_name="rules",
        strategy_version="rules-v1.1",
        divergence_detected=True,
        detection_score=1.0,
        detection_reason="category_divergence",
    )
    store.add_all([focus, metric])
    store.flush()
    action = InterventionStatus.ACCEPTED if index == 0 else InterventionStatus.INTENTIONAL_USE
    intervention = Intervention(
        id=uuid4(),
        profile_id=profile.id,
        usage_metric_id=metric.id,
        intention_id=intention.id,
        strategy_name="rules",
        strategy_version="rules-v1.1",
        score=1.0,
        reason_code="category_divergence",
        message="Return to the declared activity?",
        explanation="Aggregated category mismatch.",
        status=action,
        generated_at=NOW - timedelta(minutes=20),
        responded_at=NOW - timedelta(minutes=15),
    )
    store.add(intervention)
    store.flush()
    response = InterventionResponseEvent(
        profile_id=profile.id,
        client_response_id=uuid4(),
        intervention_id=intervention.id,
        action=action,
        responded_at=intervention.responded_at,
    )
    feedback = InterventionFeedback(
        profile_id=profile.id,
        intervention_id=intervention.id,
        rating="incorrect" if index else "useful",
        false_positive=bool(index),
        created_at=NOW - timedelta(minutes=14),
    )
    consents = [
        ConsentEvent(
            profile_id=profile.id,
            consent_type=consent_type,
            notice_version=notice_version,
            action=consent_action,
            occurred_at=NOW - timedelta(hours=1),
        )
        for consent_type, notice_version, consent_action in (
            (
                ConsentType.PRIVACY_NOTICE,
                settings.privacy_notice_version,
                ConsentAction.ACKNOWLEDGED,
            ),
            (
                ConsentType.USAGE_METRICS_PROCESSING,
                settings.usage_metrics_notice_version,
                ConsentAction.GRANTED,
            ),
        )
    ]
    store.add_all([response, feedback, *consents])
    store.commit()
    return SimpleNamespace(
        profile_id=profile.id,
        token=token,
        headers={"Authorization": f"Bearer {token}"},
        intention_id=intention.id,
        focus_session_id=focus.id,
        intervention_id=intervention.id,
        intention=intention,
        focus=focus,
        metric=metric,
        intervention=intervention,
        response=response,
        feedback=feedback,
        consents=consents,
    )


@pytest.fixture
async def owners_client(monkeypatch):
    # SQLite owner-isolation tests must not inherit runtime authentication flags.
    # Email-auth tests explicitly enable the feature and mock the PostgreSQL limiter.
    monkeypatch.setattr(settings, "app_env", "test")
    monkeypatch.setattr(settings, "rate_limit_enabled", False)
    monkeypatch.setattr(settings, "email_auth_enabled", False)
    monkeypatch.setattr(settings, "auth_detailed_errors", False)
    engine = create_engine("sqlite://")

    @event.listens_for(engine, "connect")
    def enable_foreign_keys(connection, _):
        connection.execute("PRAGMA foreign_keys=ON")

    Base.metadata.create_all(engine)
    with Session(engine, expire_on_commit=False) as store:
        owners = [seed_owner(store, index) for index in range(2)]
        db = AsyncMock(spec=AsyncSession)
        for method in (
            "add",
            "scalar",
            "scalars",
            "execute",
            "get",
            "flush",
            "commit",
            "refresh",
            "rollback",
            "delete",
        ):
            getattr(db, method).side_effect = getattr(store, method)
        test_app = FastAPI()
        test_app.include_router(api_router, prefix="/api/v1")
        test_app.add_exception_handler(AppError, app_error_handler)
        test_app.add_exception_handler(RequestValidationError, validation_error_handler)
        test_app.dependency_overrides[get_db] = lambda: db
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=test_app), base_url="http://test"
        ) as client:
            yield SimpleNamespace(client=client, db=db, store=store, owners=owners)
    engine.dispose()


def snapshot(store, profile_id=None):
    result = {}
    for table in Base.metadata.sorted_tables:
        statement = select(table)
        if profile_id is not None:
            if table.name == "anonymous_profiles":
                statement = statement.where(table.c.id == profile_id)
            elif "profile_id" in table.c:
                statement = statement.where(table.c.profile_id == profile_id)
            else:
                continue
        result[table.name] = sorted(repr(tuple(row)) for row in store.execute(statement))
    return result


def assert_no_writes(h, before):
    h.db.add.assert_not_called()
    h.db.delete.assert_not_awaited()
    h.db.flush.assert_not_awaited()
    h.db.commit.assert_not_awaited()
    assert not h.store.new
    assert not h.store.dirty
    assert not h.store.deleted
    assert snapshot(h.store) == before


@pytest.mark.parametrize("method,path,kind", PROTECTED_OPERATIONS)
async def test_all_protected_operations_reject_missing_credentials(
    owners_client, method, path, kind
):
    h = owners_client
    before = snapshot(h.store)
    response = await h.client.request(
        method,
        "/api/v1"
        + path.format(
            **{
                **vars(h.owners[0]),
                "message_id": uuid4(),
                "execution_id": uuid4(),
                "check_in_id": uuid4(),
                "goal_id": uuid4(),
                "agenda_item_id": uuid4(),
                "task_id": uuid4(),
                "habit_id": uuid4(),
                "completed_on": NOW.date().isoformat(),
            }
        ),
        json=payload(kind),
    )
    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    assert response.json() == {
        "error": {"code": "unauthorized", "message": "A valid anonymous session is required"}
    }
    h.db.scalar.assert_not_awaited()
    assert_no_writes(h, before)


def test_authentication_inventory_preserves_public_routes():
    from app.main import app

    schema = app.openapi()
    protected = {
        (method.upper(), path.removeprefix("/api/v1"))
        for path, operations in schema["paths"].items()
        for method, operation in operations.items()
        if operation.get("security") and {} not in operation["security"]
    }
    assert protected == {(method, path) for method, path, _ in PROTECTED_OPERATIONS} | {
        ("GET", "/privacy/deletion-receipt")
    }
    assert schema["paths"]["/api/v1/privacy/deletion-receipt"]["get"]["security"] == [
        {"DeletionRecovery": []}
    ]
    google_security = schema["paths"]["/api/v1/auth/google"]["post"]["security"]
    assert len(google_security) == 2
    assert {} in google_security and {"HTTPBearer": []} in google_security
    assert "403" in schema["paths"]["/api/v1/profiles/me/display-name"]["put"]["responses"]
    for path, method in (
        ("/health", "get"),
        ("/ready", "get"),
        ("/sessions/anonymous", "post"),
        ("/auth/login", "post"),
        ("/auth/password-reset/request", "post"),
        ("/auth/password-reset/verify", "post"),
        ("/auth/password-reset/confirm", "post"),
    ):
        assert not schema["paths"]["/api/v1" + path][method].get("security")


@pytest.mark.parametrize("actor", [0, 1])
@pytest.mark.parametrize(
    "collection",
    ["intentions", "usage-metrics", "interventions", "privacy/consent-events", "responses"],
)
async def test_collections_return_only_authenticated_owner_rows(owners_client, actor, collection):
    h = owners_client
    own, other = h.owners[actor], h.owners[1 - actor]
    path = (
        collection
        if collection != "responses"
        else f"interventions/{own.intervention_id}/responses"
    )
    expected = {
        "intentions": [own.intention.id],
        "usage-metrics": [own.metric.id],
        "interventions": [own.intervention.id],
        "privacy/consent-events": [item.id for item in own.consents],
        "responses": [own.response.id],
    }[collection]
    before = snapshot(h.store)
    response = await h.client.get(
        "/api/v1/" + path, headers=own.headers, params={"profile_id": str(other.profile_id)}
    )
    assert response.status_code == 200
    assert {item["id"] for item in response.json()} == {str(item) for item in expected}
    assert all("profile_id" not in item for item in response.json())
    assert_no_writes(h, before)


@pytest.mark.parametrize("actor", [0, 1])
@pytest.mark.parametrize(
    "method,path,kind,resource",
    [
        ("GET", "/intentions/{id}", None, "intention_id"),
        ("PATCH", "/intentions/{id}", "intention_update", "intention_id"),
        ("PATCH", "/focus-sessions/{id}/finish", "finish", "focus_session_id"),
        ("POST", "/interventions/{id}/responses", "response", "intervention_id"),
        ("GET", "/interventions/{id}/responses", None, "intervention_id"),
        ("PUT", "/interventions/{id}/feedback", "feedback", "intervention_id"),
    ],
)
async def test_foreign_and_missing_resources_are_indistinguishable_and_unchanged(
    owners_client, actor, method, path, kind, resource
):
    h = owners_client
    own, other = h.owners[actor], h.owners[1 - actor]
    before = snapshot(h.store)
    responses = [
        await h.client.request(
            method, "/api/v1" + path.format(id=resource_id), headers=own.headers, json=payload(kind)
        )
        for resource_id in (getattr(other, resource), uuid4())
    ]
    assert [item.status_code for item in responses] == [404, 404]
    assert responses[0].json() == responses[1].json()
    assert responses[0].json()["error"]["code"] == "not_found"
    assert_no_writes(h, before)


@pytest.mark.parametrize("actor", [0, 1])
@pytest.mark.parametrize(
    "route,kind,relation",
    [
        ("focus-sessions", "focus", "intention_id"),
        ("usage-metrics", "metric", "intention_id"),
        ("usage-metrics", "metric", "focus_session_id"),
    ],
)
async def test_foreign_context_cannot_be_linked_to_owned_data(
    owners_client, actor, route, kind, relation
):
    h = owners_client
    own, other = h.owners[actor], h.owners[1 - actor]
    before = snapshot(h.store)
    responses = [
        await h.client.post(
            "/api/v1/" + route,
            headers=own.headers,
            json={**payload(kind), relation: str(resource_id)},
        )
        for resource_id in (getattr(other, relation), uuid4())
    ]
    assert [item.status_code for item in responses] == [404, 404]
    assert responses[0].json() == responses[1].json()
    assert_no_writes(h, before)


@pytest.mark.parametrize("actor", [0, 1])
async def test_owned_relations_are_accepted_without_touching_the_other_profile(
    owners_client, actor
):
    h = owners_client
    own, other = h.owners[actor], h.owners[1 - actor]
    before_other = snapshot(h.store, other.profile_id)
    focus = await h.client.post(
        "/api/v1/focus-sessions",
        headers=own.headers,
        json={
            **payload("focus"),
            "intention_id": str(own.intention_id),
            "category": own.intention.category,
            "category_taxonomy_version": own.intention.category_taxonomy_version,
        },
    )
    assert focus.status_code == 201
    assert focus.json()["intention_id"] == str(own.intention_id)
    metric = await h.client.post(
        "/api/v1/usage-metrics",
        headers=own.headers,
        json={
            **payload("metric"),
            "focus_session_id": str(own.focus_session_id),
            "window_start": (NOW - timedelta(minutes=50)).isoformat(),
            "window_end": (NOW - timedelta(minutes=40)).isoformat(),
        },
    )
    assert metric.status_code == 201
    assert metric.json()["metric"]["focus_session_id"] == str(own.focus_session_id)
    assert snapshot(h.store, other.profile_id) == before_other


@pytest.mark.parametrize(
    "method,path,kind",
    [(method, path, kind) for method, path, kind in PROTECTED_OPERATIONS if kind is not None]
    + [("POST", "/sessions/anonymous", "anonymous")],
)
async def test_request_body_cannot_replace_authenticated_owner(owners_client, method, path, kind):
    h = owners_client
    own, other = h.owners
    before = snapshot(h.store)
    response = await h.client.request(
        method,
        "/api/v1"
        + path.format(
            **{
                **vars(own),
                "message_id": uuid4(),
                "execution_id": uuid4(),
                "check_in_id": uuid4(),
                "goal_id": uuid4(),
                "agenda_item_id": uuid4(),
                "task_id": uuid4(),
                "habit_id": uuid4(),
                "completed_on": NOW.date().isoformat(),
            }
        ),
        headers=own.headers,
        json={**payload(kind), "profile_id": str(other.profile_id)},
    )
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    assert any(
        error["location"] == ["body", "profile_id"] for error in response.json()["error"]["details"]
    )
    assert_no_writes(h, before)


@pytest.mark.parametrize("actor", [0, 1])
async def test_self_profile_and_preferences_update_only_authenticated_owner(owners_client, actor):
    h = owners_client
    own, other = h.owners[actor], h.owners[1 - actor]
    before_other = snapshot(h.store, other.profile_id)
    profile = await h.client.put(
        "/api/v1/profiles/me/improvement-areas", headers=own.headers, json=payload("areas")
    )
    assert profile.status_code == 200
    assert profile.json()["id"] == str(own.profile_id)
    assert profile.json()["improvement_areas"] == ["presence"]
    preference = await h.client.put(
        "/api/v1/profiles/me/intervention-preferences",
        headers=own.headers,
        json=payload("preferences"),
    )
    assert preference.status_code == 200
    assert preference.json()["max_per_24_hours"] == 0
    read = await h.client.get("/api/v1/profiles/me/intervention-preferences", headers=own.headers)
    assert read.json() == preference.json()
    assert snapshot(h.store, other.profile_id) == before_other


async def test_weekly_summary_executes_all_aggregates_with_owner_isolation(owners_client):
    h = owners_client
    before = snapshot(h.store)
    for index, own in enumerate(h.owners):
        response = await h.client.get("/api/v1/summaries/weekly", headers=own.headers)
        assert response.status_code == 200
        expected = {
            "observed_usage_seconds": 120 if index == 0 else 420,
            "focus_sessions_started": 1,
            "focus_sessions_completed": 1,
            "interventions_generated": 1,
            "interventions_accepted": 1 if index == 0 else 0,
            "intentional_use_responses": index,
            "feedback_false_positives": index,
        }
        assert {key: response.json()[key] for key in expected} == expected
    assert_no_writes(h, before)


async def test_foreign_interventions_do_not_exhaust_own_rate_limit(owners_client):
    h = owners_client
    own, other = h.owners
    h.store.execute(delete(Intervention).where(Intervention.profile_id == own.profile_id))
    h.store.commit()
    before_other = snapshot(h.store, other.profile_id)
    response = await h.client.post(
        "/api/v1/usage-metrics",
        headers=own.headers,
        json={
            **payload("metric"),
            "intention_id": str(own.intention_id),
            "observed_duration_seconds": 600,
            "opening_count": 4,
        },
    )
    assert response.status_code == 201
    assert response.json()["intervention"] is not None
    assert response.json()["intervention"]["intention_id"] == str(own.intention_id)
    assert snapshot(h.store, other.profile_id) == before_other


async def test_client_metric_id_and_replays_are_scoped_to_each_profile(owners_client):
    h = owners_client
    body = payload("metric")
    recorded = []
    for own in h.owners:
        created = await h.client.post("/api/v1/usage-metrics", headers=own.headers, json=body)
        assert created.status_code == 201
        assert created.json()["replayed"] is False
        recorded.append(created.json())
    assert recorded[0]["metric"]["id"] != recorded[1]["metric"]["id"]
    before = snapshot(h.store)
    for own, original in zip(h.owners, recorded, strict=True):
        replayed = await h.client.post("/api/v1/usage-metrics", headers=own.headers, json=body)
        assert replayed.status_code == 200
        assert replayed.json() == {**original, "replayed": True}
    assert snapshot(h.store) == before


@pytest.mark.parametrize("actor", [0, 1])
async def test_profile_deletion_removes_only_authenticated_owner_graph(owners_client, actor):
    h = owners_client
    own, other = h.owners[actor], h.owners[1 - actor]
    before_other = snapshot(h.store, other.profile_id)
    response = await h.client.delete("/api/v1/profiles/me", headers=own.headers)
    assert response.status_code == 200
    assert all(not rows for rows in snapshot(h.store, own.profile_id).values())
    assert snapshot(h.store, other.profile_id) == before_other
    assert h.store.scalar(select(DeletionReceipt)) is not None
    assert (await h.client.get("/api/v1/sessions/me", headers=own.headers)).status_code == 401
    recovered = await h.client.get("/api/v1/sessions/me", headers=other.headers)
    assert recovered.status_code == 200
    assert recovered.json()["id"] == str(other.profile_id)


async def test_health_remains_public_and_static_exercises_remain_authenticated(owners_client):
    h = owners_client
    assert (await h.client.get("/api/v1/health")).json() == {"status": "ok"}
    exercises = [await h.client.get("/api/v1/exercises", headers=own.headers) for own in h.owners]
    assert [response.status_code for response in exercises] == [200, 200]
    assert exercises[0].json() == exercises[1].json()
