"""BE-S22 HTTP/SQL checks with SQLite; PostgreSQL concurrency is covered in CI."""

from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
from pydantic import ValidationError
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from app.main import app
from app.ml.dataset import FEATURE_NAMES, FEATURE_VERSION
from app.models import GuidingIntention, InterventionPreference, UsageMetric
from app.schemas.mvp import GuidingIntentionCreate
from app.services import guiding_intentions
from app.services.detection import get_detection_strategy
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/guiding-intentions"
BASE = datetime.now(UTC) - timedelta(hours=2)


def payload(**changes):
    return {
        "client_guiding_intention_id": str(uuid4()),
        "area": "social_media",
        "statement_kind": "preset",
        "statement_key": "social_media.mindful_use.v1",
        "suggestion_frequency": "balanced",
        **changes,
    }


def instant(value):
    parsed = datetime.fromisoformat(value)
    return parsed.replace(tzinfo=UTC) if parsed.tzinfo is None else parsed.astimezone(UTC)


@pytest.fixture
def h(owners_client, monkeypatch):
    clock = Mock()
    clock.now.return_value = BASE
    monkeypatch.setattr(guiding_intentions, "datetime", clock)
    return SimpleNamespace(**vars(owners_client), owner=owners_client.owners[0], clock=clock)


async def activate(h, body=None, owner=None):
    return await h.client.post(PATH, headers=(owner or h.owner).headers, json=body or payload())


async def test_first_activation_current_and_history_are_owned(h):
    assert (await h.client.get(PATH + "/current", headers=h.owner.headers)).status_code == 404
    body = payload()
    response = await activate(h, body)
    assert response.status_code == 201
    result = response.json()
    assert result["client_guiding_intention_id"] == body["client_guiding_intention_id"]
    assert instant(result["started_at"]) == BASE
    assert result["ended_at"] is None
    assert UUID(result["id"])
    assert "profile_id" not in result
    assert (await h.client.get(PATH + "/current", headers=h.owner.headers)).json() == result
    other = h.owners[1]
    assert (await h.client.get(PATH + "/current", headers=other.headers)).status_code == 404
    assert (await h.client.get(PATH, headers=other.headers)).json() == []


@pytest.mark.parametrize("frequency,limit", [("frequent", 4), ("balanced", 2), ("calm", 1)])
async def test_replacement_closes_previous_and_preserves_preferences(h, frequency, limit):
    first = (await activate(h)).json()
    pref = h.store.get(InterventionPreference, h.owner.profile_id)
    pref.paused_until = BASE + timedelta(days=1)
    pref.quiet_start = datetime.strptime("22:00", "%H:%M").time()
    pref.quiet_end = datetime.strptime("08:00", "%H:%M").time()
    pref.time_zone = "America/Santiago"
    h.store.commit()
    h.store.refresh(pref)  # Compare persisted values: SQLite removes tzinfo.
    preserved = (pref.paused_until, pref.quiet_start, pref.quiet_end, pref.time_zone)
    h.clock.now.return_value = BASE + timedelta(minutes=1)
    second = await activate(h, payload(suggestion_frequency=frequency))
    assert second.status_code == 201
    h.store.refresh(pref)
    assert pref.max_per_24_hours == limit
    assert (pref.paused_until, pref.quiet_start, pref.quiet_end, pref.time_zone) == preserved
    previous = h.store.get(GuidingIntention, UUID(first["id"]))
    h.store.refresh(previous)
    assert previous.ended_at == instant(second.json()["started_at"]).replace(tzinfo=None)
    assert previous.ended_at > previous.started_at
    assert (
        h.store.scalar(
            select(func.count())
            .select_from(GuidingIntention)
            .where(
                GuidingIntention.profile_id == h.owner.profile_id,
                GuidingIntention.ended_at.is_(None),
            )
        )
        == 1
    )


async def test_missing_preferences_are_created_with_current_defaults(h):
    h.store.delete(h.store.get(InterventionPreference, h.owner.profile_id))
    h.store.commit()
    assert (await activate(h, payload(suggestion_frequency="calm"))).status_code == 201
    pref = h.store.get(InterventionPreference, h.owner.profile_id)
    assert (pref.max_per_24_hours, pref.time_zone) == (1, "UTC")
    assert pref.paused_until is pref.quiet_start is pref.quiet_end is None


async def test_replays_and_conflicts_do_not_reactivate_or_reset_preferences(h):
    first_payload = payload()
    first = await activate(h, first_payload)
    replay = await activate(h, first_payload)
    assert replay.status_code == 200
    assert replay.json() == first.json()
    second = await activate(h, payload(statement_kind="custom_local", statement_key=None))
    assert second.status_code == 201
    pref = h.store.get(InterventionPreference, h.owner.profile_id)
    pref.max_per_24_hours = 9
    h.store.commit()
    historical = await activate(h, first_payload)
    assert historical.status_code == 200
    assert historical.json()["ended_at"] is not None
    assert (await h.client.get(PATH + "/current", headers=h.owner.headers)).json() == second.json()
    h.store.refresh(pref)
    assert pref.max_per_24_hours == 9
    before = h.store.scalar(select(func.count()).select_from(GuidingIntention))
    conflict = await activate(h, {**first_payload, "suggestion_frequency": "calm"})
    assert conflict.status_code == 409
    assert h.store.scalar(select(func.count()).select_from(GuidingIntention)) == before
    assert pref.max_per_24_hours == 9
    # The client's UUID is scoped to its authenticated owner.
    assert (await activate(h, first_payload, h.owners[1])).status_code == 201


async def test_history_pagination_stable_and_includes_common_headers(h):
    ids = [(await activate(h)).json()["id"] for _ in range(4)]
    pages = [
        await h.client.get(PATH, headers=h.owner.headers, params={"limit": 2, "offset": n})
        for n in (0, 2, 4)
    ]
    assert [row["id"] for page in pages for row in page.json()] == ids[::-1]
    for offset, page in zip((0, 2, 4), pages, strict=True):
        assert page.headers["X-Total-Count"] == "4"
        assert page.headers["X-Limit"] == "2"
        assert page.headers["X-Offset"] == str(offset)
    assert pages[-1].json() == []
    for params in ({"limit": 101}, {"offset": -1}):
        assert (await h.client.get(PATH, headers=h.owner.headers, params=params)).status_code == 422


@pytest.mark.parametrize(
    "field",
    [
        "profile_id",
        "statement_text",
        "title",
        "description",
        "guiding_intention_id",
        "started_at",
        "ended_at",
        "unknown",
    ],
)
async def test_private_and_server_fields_are_rejected_without_writes_or_logging(h, field, caplog):
    marker = "PRIVATE_PERSONAL_TEXT_DO_NOT_LOG"
    response = await activate(h, payload(**{field: marker}))
    assert response.status_code == 422
    assert marker not in response.text
    assert marker not in caplog.text
    assert h.store.scalar(select(func.count()).select_from(GuidingIntention)) == 0


@pytest.mark.parametrize(
    "changes",
    [
        {"area": "arbitrary"},
        {"suggestion_frequency": "never"},
        {"statement_kind": "text"},
        {"statement_key": None},
        {"statement_key": ""},
        {"statement_key": "a" * 65},
        {"statement_key": "visible text"},
        {"statement_key": "../secret"},
        {"statement_key": "Uppercase"},
        {"statement_key": "key\n"},
        {"statement_kind": "custom_local"},
        {"client_guiding_intention_id": "not-a-uuid"},
    ],
)
async def test_invalid_controlled_values_return_422(h, changes):
    assert (await activate(h, payload(**changes))).status_code == 422
    assert h.store.scalar(select(func.count()).select_from(GuidingIntention)) == 0


@pytest.mark.parametrize(
    "area",
    ["social_media", "focus_study", "rest", "organization_goals", "emotional_wellbeing", "other"],
)
def test_all_areas_and_custom_local_without_statement_key(area):
    item = GuidingIntentionCreate.model_validate(
        payload(area=area, statement_kind="custom_local", statement_key=None)
    )
    assert item.statement_key is None


@pytest.mark.parametrize("method,path", [("POST", PATH), ("GET", PATH), ("GET", PATH + "/current")])
async def test_all_new_endpoints_require_bearer(h, method, path):
    response = await h.client.request(
        method, path, **({"json": payload()} if method == "POST" else {})
    )
    assert response.status_code == 401


async def test_database_rejects_duplicate_current_client_and_invalid_interval(h):
    result = (await activate(h)).json()
    original = h.store.get(GuidingIntention, UUID(result["id"]))
    for changes in (
        {},
        {"ended_at": original.started_at},
        {
            "client_guiding_intention_id": original.client_guiding_intention_id,
            "ended_at": original.started_at + timedelta(seconds=1),
        },
    ):
        row = GuidingIntention(
            profile_id=h.owner.profile_id,
            started_at=original.started_at,
            **GuidingIntentionCreate.model_validate(payload()).model_dump(),
        )
        for key, value in changes.items():
            setattr(row, key, value)
        h.store.add(row)
        with pytest.raises(IntegrityError):
            h.store.commit()
        h.store.rollback()


async def metric(h, start, end, **changes):
    return await h.client.post(
        "/api/v1/usage-metrics",
        headers=h.owner.headers,
        json={
            "client_metric_id": str(uuid4()),
            "observed_category": "social",
            "category_taxonomy_version": "categories-provisional-v1",
            "window_start": start.isoformat(),
            "window_end": end.isoformat(),
            "observed_duration_seconds": 60,
            "opening_count": 0,
            **changes,
        },
    )


async def test_metric_temporal_association_crossing_owners_replay_and_no_technical_context(h):
    first = (await activate(h)).json()
    h.clock.now.return_value = BASE + timedelta(minutes=30)
    second = (await activate(h)).json()
    windows = [
        (BASE, BASE + timedelta(minutes=10), first["id"]),
        (BASE + timedelta(minutes=10), BASE + timedelta(minutes=30), first["id"]),
        (BASE + timedelta(minutes=30), BASE + timedelta(minutes=40), second["id"]),
        (BASE + timedelta(minutes=20), BASE + timedelta(minutes=40), None),
        (BASE - timedelta(minutes=10), BASE, None),
    ]
    for index, (start, end, expected) in enumerate(windows):
        # Separate categories allow testing crossing windows without weakening overlap protection.
        category = ["study", "work", "social", "video", "rest"][index]
        response = await metric(h, start, end, observed_category=category)
        assert response.status_code == 201
        result = response.json()
        assert result["metric"]["guiding_intention_id"] == expected
        assert result["metric"]["detection_reason"] == "insufficient_context"
        assert result["intervention"] is None
        stored = h.store.get(UsageMetric, UUID(result["metric"]["id"]))
        assert stored.feature_version == FEATURE_VERSION
        assert stored.feature_snapshot is None
    # Another owner cannot acquire an association to any of the above rows.
    h.owner = h.owners[1]
    response = await metric(h, BASE, BASE + timedelta(minutes=5))
    assert response.status_code == 201
    assert response.json()["metric"]["guiding_intention_id"] is None


async def test_metric_replay_preserves_association_and_snapshots_after_guiding_change(h):
    first = (await activate(h)).json()
    intention = h.owner.intention
    intention.starts_at = BASE - timedelta(minutes=5)
    intention.ends_at = BASE + timedelta(hours=1)
    h.store.commit()
    client_id = str(uuid4())
    changes = {"client_metric_id": client_id, "intention_id": str(intention.id)}
    created = await metric(h, BASE, BASE + timedelta(minutes=10), **changes)
    assert created.status_code == 201
    row = h.store.get(UsageMetric, UUID(created.json()["metric"]["id"]))
    snapshot = dict(row.feature_snapshot)
    assert set(snapshot) == set(FEATURE_NAMES)
    h.clock.now.return_value = BASE + timedelta(minutes=20)
    assert (await activate(h)).status_code == 201
    replay = await metric(h, BASE, BASE + timedelta(minutes=10), **changes)
    assert replay.status_code == 200
    assert replay.json()["metric"] == created.json()["metric"]
    assert replay.json()["metric"]["guiding_intention_id"] == first["id"]
    h.store.refresh(row)
    assert row.feature_snapshot == snapshot
    assert "guiding_intention_id" not in snapshot
    assert row.feature_version == FEATURE_VERSION
    # Actual decision remains exactly the existing strategy applied to the technical context.
    assert row.strategy_name == get_detection_strategy().name


async def test_profile_deletion_cascades_guiding_history_only_for_owner(h):
    await activate(h)
    await activate(h)
    other = (await activate(h, owner=h.owners[1])).json()
    assert (
        await h.client.delete("/api/v1/profiles/me", headers=h.owner.headers)
    ).status_code == 200
    assert h.store.scalar(select(func.count()).select_from(GuidingIntention)) == 1
    assert h.store.get(GuidingIntention, UUID(other["id"])) is not None


async def test_frequency_changes_actual_intervention_limit_without_changing_detection(h):
    now = datetime.now(UTC)
    h.owner.intention.starts_at = now - timedelta(hours=1)
    h.owner.intention.ends_at = now + timedelta(hours=1)
    h.store.commit()
    assert (await activate(h, payload(suggestion_frequency="calm"))).status_code == 201
    first = await metric(
        h,
        now - timedelta(minutes=10),
        now - timedelta(minutes=5),
        observed_duration_seconds=300,
        intention_id=str(h.owner.intention_id),
    )
    assert first.status_code == 201
    assert first.json()["metric"]["divergence_detected"] is True
    assert first.json()["intervention"] is None  # One existing intervention consumes calm's limit.
    assert (await activate(h, payload(suggestion_frequency="frequent"))).status_code == 201
    second = await metric(
        h,
        now - timedelta(minutes=5),
        now,
        observed_duration_seconds=300,
        intention_id=str(h.owner.intention_id),
    )
    assert second.status_code == 201
    assert second.json()["intervention"] is not None
    for key in ("divergence_detected", "detection_reason", "detection_score", "strategy_version"):
        assert first.json()["metric"][key] == second.json()["metric"][key]


def test_openapi_contract_separates_personal_from_technical_intentions():
    schema = app.openapi()
    create = schema["components"]["schemas"]["GuidingIntentionCreate"]
    assert create["additionalProperties"] is False
    assert set(create["properties"]) == {
        "client_guiding_intention_id",
        "area",
        "statement_kind",
        "statement_key",
        "suggestion_frequency",
    }
    for path in (PATH, PATH + "/current"):
        for operation in schema["paths"][path].values():
            assert operation["security"] == [{"HTTPBearer": []}]
    assert {"200", "201", "409", "422"} <= set(schema["paths"][PATH]["post"]["responses"])
    assert "X-Total-Count" in schema["paths"][PATH]["get"]["responses"]["200"]["headers"]
    assert (
        "guiding_intention_id"
        not in schema["components"]["schemas"]["UsageMetricCreate"]["properties"]
    )
    assert (
        "guiding_intention_id" in schema["components"]["schemas"]["UsageMetricRead"]["properties"]
    )
    assert set(schema["components"]["schemas"]["IntentionCreate"]["properties"]) == {
        "category",
        "category_taxonomy_version",
        "starts_at",
        "ends_at",
    }
    with pytest.raises(ValidationError):
        GuidingIntentionCreate.model_validate(payload(statement_text="private"))
