"""BE-9 rule, privacy and HTTP contracts against disposable SQLite."""

from datetime import UTC, datetime, time, timedelta
from itertools import permutations
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import func, select

from app.api.routes import focus as focus_routes
from app.api.routes import interventions as intervention_routes
from app.api.routes import preferences as preference_routes
from app.core.config import settings
from app.domain.enums import ConsentAction, ConsentType, GuidingIntentionArea
from app.domain.exercises import EXERCISE_IDS
from app.models import (
    ConsentEvent,
    GuidingIntention,
    Intervention,
    InterventionPreference,
    UsageMetric,
)
from app.services import consents, focus, guiding_intentions, interventions, metrics, support
from app.services.detection import get_detection_strategy
from app.services.general_usage_rules import rule_period
from tests.test_focus_contract import focus_payload
from tests.test_general_usage import payload
from tests.test_guiding_intentions import payload as guiding_payload
from tests.test_owner_isolation import owners_client as owners_client

BASE = datetime(2026, 12, 4, 12, tzinfo=UTC)
PREFERENCES = "/api/v1/profiles/me/intervention-preferences"
PATH = "/api/v1/usage-metrics"


@pytest.fixture
def h(owners_client, monkeypatch):
    monkeypatch.setattr(settings, "general_usage_capture_enabled", True)
    monkeypatch.setattr(settings, "metric_intervention_max_age_seconds", 900)
    clock = Mock()
    clock.now.return_value = BASE + timedelta(minutes=5)
    for module in (
        metrics,
        guiding_intentions,
        intervention_routes,
        preference_routes,
        support,
        consents,
        interventions,
        focus,
        focus_routes,
    ):
        monkeypatch.setattr(module, "datetime", clock)
    for owner in owners_client.owners:
        owner.consents[1].notice_version = settings.usage_metrics_general_notice_version
        owner.consents[1].occurred_at = BASE - timedelta(days=2)
        owner.intervention.generated_at = BASE - timedelta(days=2)
    owner = owners_client.owners[0]
    pref = owners_client.store.get(InterventionPreference, owner.profile_id)
    pref.max_per_24_hours = 4
    pref.recreational_daily_limit_seconds = 300
    pref.general_rules_valid_from = BASE - timedelta(days=2)
    guiding = GuidingIntention(
        profile_id=owner.profile_id,
        client_guiding_intention_id=uuid4(),
        area="social_media",
        statement_kind="custom_local",
        suggestion_frequency="frequent",
        started_at=BASE - timedelta(days=2),
    )
    owners_client.store.add(guiding)
    owners_client.store.commit()
    owners_client.store.refresh(pref)
    return SimpleNamespace(
        **vars(owners_client), owner=owner, pref=pref, guiding=guiding, clock=clock
    )


async def submit(h, category="social", seconds=120, start=BASE, end=None, **changes):
    h.store.commit()
    result = await h.client.post(
        PATH,
        headers=h.owner.headers,
        json=payload(
            observed_category=category,
            observed_duration_seconds=seconds,
            window_start=start.isoformat(),
            window_end=(end or start + timedelta(minutes=5)).isoformat(),
            **changes,
        ),
    )
    assert result.status_code in (200, 201), result.text
    return result.json()


async def deliverable(h, **params):
    result = await h.client.get(
        "/api/v1/interventions",
        headers=h.owner.headers,
        params={"deliverable_only": True, **params},
    )
    assert result.status_code == 200, result.text
    return result


def rest(h, start=time(11), end=time(13), minimum=300):
    h.guiding.area = GuidingIntentionArea.REST
    h.pref.rest_start, h.pref.rest_end = start, end
    h.pref.rest_minimum_usage_seconds = minimum
    h.store.commit()


def event(h, at, action="granted", version=None):
    row = ConsentEvent(
        profile_id=h.owner.profile_id,
        consent_type=ConsentType.USAGE_METRICS_PROCESSING,
        action=ConsentAction(action),
        notice_version=version or settings.usage_metrics_general_notice_version,
        occurred_at=at,
    )
    h.store.add(row)
    h.store.commit()


@pytest.mark.parametrize("order", list(permutations(("social", "video", "entertainment"))))
async def test_exact_cross_category_threshold_independent_of_arrival_order(h, order):
    for index, category in enumerate(order):
        result = await submit(h, category, 120 if category == "social" else 90)
        assert bool(result["intervention"]) is (index == 2)
    alert = result["intervention"]
    assert alert["reason_code"] == "recreational_daily_limit_reached"
    assert alert["strategy_version"] == "rules-general-v1"
    assert alert["recommended_action"] == {"kind": "open_exercise", "exercise_id": "screenBreak"}
    assert alert["recommended_action"]["exercise_id"] in EXERCISE_IDS
    assert "300" in alert["explanation"]
    assert result["metric"]["intention_id"] is result["metric"]["focus_session_id"] is None
    row = h.store.get(UsageMetric, UUID(result["metric"]["id"]))
    assert row.feature_snapshot is None and row.feature_exclusion_reason == "invalid_context"
    assert datetime.fromisoformat(alert["generated_at"]) == datetime.fromisoformat(
        result["metric"]["created_at"]
    )
    assert len((await deliverable(h)).json()) == 1


@pytest.mark.parametrize(
    "limit,seconds,expected",
    [(None, 300, False), (301, 300, False), (299, 299, True), (1, 1, True)],
)
async def test_limit_is_explicit_personal_and_exact(h, limit, seconds, expected):
    h.pref.recreational_daily_limit_seconds = limit
    assert bool((await submit(h, seconds=seconds))["intervention"]) is expected


@pytest.mark.parametrize(
    "category", ["communication", "study", "work", "wellbeing", "rest", "other", "unknown"]
)
async def test_recreational_rule_excludes_non_recreational_categories(h, category):
    assert (await submit(h, category, 300))["intervention"] is None
    # A non-recreational row never contributes to another eligible window.
    h.clock.now.return_value = BASE + timedelta(minutes=10)
    assert (await submit(h, seconds=1, start=BASE + timedelta(minutes=5)))["intervention"] is None


@pytest.mark.parametrize(
    "area", ["focus_study", "organization_goals", "emotional_wellbeing", "other"]
)
async def test_other_intentions_do_not_fabricate_general_triggers(h, area):
    h.guiding.area = GuidingIntentionArea(area)
    assert (await submit(h, seconds=300))["intervention"] is None


@pytest.mark.parametrize("coverage", [False, None])
async def test_incomplete_evidence_never_contributes(h, coverage):
    assert (await submit(h, seconds=300, coverage_complete=coverage))["intervention"] is None
    h.clock.now.return_value = BASE + timedelta(minutes=10)
    assert (await submit(h, seconds=1, start=BASE + timedelta(minutes=5)))["intervention"] is None


async def test_stale_history_contributes_only_after_fresh_eligible_trigger(h):
    h.clock.now.return_value = BASE + timedelta(hours=1)
    assert (await submit(h, seconds=299))["intervention"] is None
    result = await submit(h, seconds=1, start=BASE + timedelta(minutes=55))
    assert result["intervention"] is not None


async def test_fresh_out_of_order_windows_use_all_observed_evidence(h):
    assert (
        await submit(
            h, "video", 180, start=BASE + timedelta(minutes=2), end=BASE + timedelta(minutes=5)
        )
    )["intervention"] is None
    assert (await submit(h, seconds=120, end=BASE + timedelta(minutes=2)))["intervention"]


async def test_day_rollover_and_midnight_crossings_are_not_prorated(h):
    # UTC+14 makes this local date differ from UTC.
    h.pref.time_zone = "Pacific/Kiritimati"
    h.clock.now.return_value = BASE - timedelta(hours=2) + timedelta(minutes=1)
    crossing = await submit(
        h,
        seconds=60,
        start=BASE - timedelta(hours=2, minutes=1),
        end=BASE - timedelta(hours=2) + timedelta(minutes=1),
    )
    assert crossing["intervention"] is None
    h.clock.now.return_value = BASE + timedelta(minutes=5)
    assert (await submit(h, seconds=300))["intervention"]
    next_day = BASE + timedelta(days=1)
    h.clock.now.return_value = next_day + timedelta(minutes=5)
    assert (await submit(h, seconds=299, start=next_day))["intervention"] is None
    h.clock.now.return_value += timedelta(minutes=5)
    assert (await submit(h, seconds=1, start=next_day + timedelta(minutes=5)))["intervention"]


@pytest.mark.parametrize("style", ["brief", "reflective", "practical"])
@pytest.mark.parametrize("kind", ["social", "rest"])
async def test_styles_preserve_intention_messages_and_real_actions(h, style, kind):
    h.pref.support_style = style
    if kind == "rest":
        rest(h)
    alert = (await submit(h, seconds=300))["intervention"]
    assert ("descanso" if kind == "rest" else "recreativas") in alert["message"]
    assert alert["recommended_action"]["exercise_id"] == (
        "breathing" if kind == "rest" else "screenBreak"
    )


@pytest.mark.parametrize(
    "at,expected", [(10, False), (11, False), (12, True), (13, False), (14, False)]
)
async def test_rest_same_day_exact_boundaries(h, at, expected):
    rest(h)
    now = BASE.replace(hour=at)
    h.clock.now.return_value = now
    alert = (await submit(h, seconds=300, start=now - timedelta(minutes=5), end=now))[
        "intervention"
    ]
    assert bool(alert) is expected


async def test_rest_crosses_midnight_and_accumulates_between_dates(h):
    rest(h, time(22), time(8), 300)
    first = BASE.replace(hour=23, minute=55)
    h.clock.now.return_value = first + timedelta(minutes=5)
    assert (await submit(h, seconds=120, start=first))["intervention"] is None
    second = first + timedelta(minutes=5)
    h.clock.now.return_value = second + timedelta(minutes=5)
    assert (await submit(h, "communication", 180, start=second))["intervention"]
    h.clock.now.return_value += timedelta(minutes=5)
    assert (await submit(h, seconds=300, start=second + timedelta(minutes=5)))[
        "intervention"
    ] is None


@pytest.mark.parametrize("configured", [False, True])
async def test_rest_minimum_and_no_default_schedule(h, configured):
    h.guiding.area = GuidingIntentionArea.REST
    if configured:
        rest(h, minimum=301)
    assert (await submit(h, seconds=300))["intervention"] is None


@pytest.mark.parametrize(
    "configuration",
    [
        {"suggestions_enabled": False},
        {"intention_deviation_enabled": False},
        {"support_style": "disabled"},
        {"paused_until": BASE + timedelta(hours=1)},
        {"quiet_start": time(11), "quiet_end": time(13)},
        {"max_per_24_hours": 0},
    ],
)
async def test_existing_preferences_veto_generation(h, configuration):
    for key, value in configuration.items():
        setattr(h.pref, key, value)
    assert (await submit(h, seconds=300))["intervention"] is None


async def test_quiet_schedule_is_independent_of_rest_schedule(h):
    rest(h)
    h.pref.quiet_start, h.pref.quiet_end = time(22), time(8)
    assert (await submit(h, seconds=300))["intervention"]


@pytest.mark.parametrize(
    "action", ["accepted", "rejected", "dismissed", "postponed", "intentional_use"]
)
async def test_responses_retries_and_restarts_never_reset_suppression(h, action):
    alert = (await submit(h, seconds=300))["intervention"]
    body = {"client_response_id": str(uuid4()), "action": action}
    if action == "postponed":
        body["postponed_until"] = (h.clock.now.return_value + timedelta(minutes=1)).isoformat()
    response = await h.client.post(
        f"/api/v1/interventions/{alert['id']}/responses", headers=h.owner.headers, json=body
    )
    assert response.status_code == 200, response.text
    h.store.expire_all()  # Decisions must survive rebuilding ORM state.
    h.clock.now.return_value += timedelta(minutes=5)
    assert (await submit(h, seconds=300, start=BASE + timedelta(minutes=5)))["intervention"] is None


async def test_http_replay_returns_same_metric_and_intervention(h):
    client_id = str(uuid4())
    first = await submit(h, seconds=300, client_metric_id=client_id)
    again = await submit(h, seconds=300, client_metric_id=client_id)
    assert again["replayed"] is True
    assert first["intervention"] == again["intervention"]
    assert (
        h.store.scalar(
            select(func.count())
            .select_from(Intervention)
            .where(Intervention.strategy_version == "rules-general-v1")
        )
        == 1
    )


@pytest.mark.parametrize(
    "change",
    [
        "flag",
        "revoke",
        "downgrade",
        "regrant",
        "intention",
        "suggestions",
        "deviation",
        "pause",
        "quiet",
        "config",
        "stale",
    ],
)
async def test_delivery_rechecks_current_authorization_and_preserves_history(
    h, monkeypatch, change
):
    alert = (await submit(h, seconds=300))["intervention"]
    assert len((await deliverable(h)).json()) == 1
    now = h.clock.now.return_value + timedelta(seconds=1)
    h.clock.now.return_value = now
    if change == "flag":
        monkeypatch.setattr(settings, "general_usage_capture_enabled", False)
    elif change in {"revoke", "downgrade", "regrant"}:
        event(
            h,
            now,
            "revoked" if change != "downgrade" else "granted",
            version=settings.usage_metrics_notice_version,
        )
        if change == "regrant":
            event(h, now + timedelta(microseconds=1))
    elif change == "intention":
        response = await h.client.post(
            "/api/v1/guiding-intentions", headers=h.owner.headers, json=guiding_payload(area="rest")
        )
        assert response.status_code == 201
    elif change == "suggestions":
        h.pref.suggestions_enabled = False
    elif change == "deviation":
        h.pref.intention_deviation_enabled = False
    elif change == "pause":
        h.pref.paused_until = now + timedelta(hours=1)
    elif change == "quiet":
        h.pref.quiet_start, h.pref.quiet_end = time(11), time(13)
    elif change == "config":
        response = await h.client.patch(
            PREFERENCES, headers=h.owner.headers, json={"recreational_daily_limit_seconds": 301}
        )
        assert response.status_code == 200
    else:
        h.clock.now.return_value += timedelta(seconds=901)
    h.store.commit()
    result = await deliverable(h, limit=1)
    assert result.json() == [] and result.headers["X-Total-Count"] == "0"
    history = await h.client.get(f"/api/v1/interventions/{alert['id']}", headers=h.owner.headers)
    assert history.status_code == 200 and history.json()["status"] == "pending"
    assert history.json()["message"] == alert["message"]
    ctx = await h.client.post(
        "/api/v1/support/context",
        headers=h.owner.headers,
        json={"trigger": "intervention", "intervention_id": alert["id"]},
    )
    assert ctx.status_code == 200, ctx.text
    assert ctx.json()["message"] is None


async def test_new_authorization_excludes_old_accumulated_evidence(h):
    assert (await submit(h, seconds=299))["intervention"] is None
    at = BASE + timedelta(minutes=5)
    event(h, at, "revoked")
    event(h, at + timedelta(seconds=1))
    h.clock.now.return_value = BASE + timedelta(minutes=11)
    assert (
        await submit(h, seconds=1, start=at + timedelta(seconds=1), end=at + timedelta(minutes=5))
    )["intervention"] is None


async def test_changed_configuration_excludes_crossing_and_earlier_windows(h):
    assert (await submit(h, seconds=299))["intervention"] is None
    h.clock.now.return_value = BASE + timedelta(minutes=6)
    patch = await h.client.patch(
        PREFERENCES, headers=h.owner.headers, json={"recreational_daily_limit_seconds": 301}
    )
    assert patch.status_code == 200
    h.clock.now.return_value += timedelta(minutes=4)
    assert (await submit(h, seconds=300, start=BASE + timedelta(minutes=5)))["intervention"] is None
    h.clock.now.return_value += timedelta(minutes=5)
    assert (await submit(h, seconds=1, start=BASE + timedelta(minutes=10)))["intervention"] is None


async def test_configuration_and_intention_edits_cannot_reset_suppression(h):
    assert (await submit(h, seconds=300))["intervention"]
    h.clock.now.return_value += timedelta(seconds=1)
    response = await h.client.patch(
        PREFERENCES,
        headers=h.owner.headers,
        json={"time_zone": "Etc/GMT+12", "recreational_daily_limit_seconds": 1},
    )
    assert response.status_code == 200
    # Change away and back without reusing the old guiding activation.
    for area in ("rest", "social_media"):
        response = await h.client.post(
            "/api/v1/guiding-intentions",
            headers=h.owner.headers,
            json=guiding_payload(area=area, statement_kind="custom_local", statement_key=None),
        )
        assert response.status_code == 201
        h.clock.now.return_value += timedelta(seconds=1)
    h.clock.now.return_value = BASE + timedelta(minutes=11)
    assert (await submit(h, seconds=300, start=BASE + timedelta(minutes=6)))["intervention"] is None


@pytest.mark.parametrize(
    "body",
    [
        {"recreational_daily_limit_seconds": 0},
        {"recreational_daily_limit_seconds": 86401},
        {"recreational_daily_limit_seconds": True},
        {"recreational_daily_limit_seconds": "300"},
        {"rest_start": "22:00:00"},
        {"rest_start": "22:00:00", "rest_end": "22:00:00", "rest_minimum_usage_seconds": 300},
        {"rest_start": "22:00:00+03:00", "rest_end": "08:00:00", "rest_minimum_usage_seconds": 300},
        {"rest_start": "22:00:00", "rest_end": "08:00:00", "rest_minimum_usage_seconds": 0},
        {"time_zone": "Invalid/Zone"},
        {"general_rules_valid_from": BASE.isoformat()},
    ],
)
async def test_preference_validation_is_atomic(h, body):
    response = await h.client.patch(PREFERENCES, headers=h.owner.headers, json=body)
    assert response.status_code == 422, response.text
    h.store.refresh(h.pref)
    assert h.pref.recreational_daily_limit_seconds == 300
    assert h.pref.rest_start is None


async def test_old_clients_preserve_additive_preferences_and_same_patch_preserves_epoch(h):
    rest(h)
    before = h.pref.general_rules_valid_from
    for method, body in (
        ("PUT", {"max_per_24_hours": 4}),
        ("PATCH", {"recreational_daily_limit_seconds": 300}),
        ("PATCH", {"notifications_enabled": True}),
    ):
        response = await h.client.request(method, PREFERENCES, headers=h.owner.headers, json=body)
        assert response.status_code == 200, response.text
        assert response.json()["recreational_daily_limit_seconds"] == 300
        assert response.json()["rest_start"] == "11:00:00"
        h.store.refresh(h.pref)
        assert h.pref.general_rules_valid_from == before
    cleared = await h.client.patch(
        PREFERENCES,
        headers=h.owner.headers,
        json={
            "rest_start": None,
            "rest_end": None,
            "rest_minimum_usage_seconds": None,
            "recreational_daily_limit_seconds": None,
        },
    )
    assert cleared.status_code == 200
    assert cleared.json()["general_rules_valid_from"] is not None


@pytest.mark.parametrize(
    "area,begin,finish,instant,hours",
    [
        ("social_media", None, None, "2026-03-08T12:00:00+00:00", 23),
        ("social_media", None, None, "2026-11-01T12:00:00+00:00", 25),
        ("rest", "22:00", "08:00", "2026-03-08T10:00:00+00:00", 9),
        ("rest", "22:00", "08:00", "2026-11-01T10:00:00+00:00", 11),
        ("rest", "02:30", "08:00", "2026-03-08T10:00:00+00:00", None),
        ("rest", "01:30", "08:00", "2026-11-01T10:00:00+00:00", 6.5),
    ],
)
def test_dst_uses_actual_instants_and_conservative_endpoint_policy(
    area, begin, finish, instant, hours
):
    pref = InterventionPreference(
        time_zone="America/New_York",
        recreational_daily_limit_seconds=300,
        rest_start=time.fromisoformat(begin) if begin else None,
        rest_end=time.fromisoformat(finish) if finish else None,
        rest_minimum_usage_seconds=300,
    )
    result = rule_period(datetime.fromisoformat(instant), pref, GuidingIntentionArea(area))
    if hours is None:
        assert result is None
    else:
        assert (result.end - result.start).total_seconds() == hours * 3600


def test_santiago_midnight_gap_has_shared_real_day_boundary():
    pref = InterventionPreference(
        time_zone="America/Santiago", recreational_daily_limit_seconds=300
    )
    prev = rule_period(
        datetime(2026, 9, 5, 12, tzinfo=UTC), pref, GuidingIntentionArea.SOCIAL_MEDIA
    )
    current = rule_period(
        datetime(2026, 9, 6, 12, tzinfo=UTC), pref, GuidingIntentionArea.SOCIAL_MEDIA
    )
    assert prev.end == current.start
    assert (current.end - current.start).total_seconds() == 23 * 3600


async def test_general_rules_operate_even_if_historical_backend_is_random_forest(h, monkeypatch):
    historical = get_detection_strategy()
    evaluate = Mock(side_effect=AssertionError("Historical strategy must not run"))
    monkeypatch.setattr(historical, "evaluate", evaluate)
    monkeypatch.setattr(settings, "detection_backend", "random_forest")
    result = await submit(h, seconds=300)
    assert result["intervention"]["strategy_version"] == "rules-general-v1"
    evaluate.assert_not_called()


async def test_global_frequency_includes_interventions_from_other_strategies(h):
    h.pref.max_per_24_hours = 1
    h.owner.intervention.generated_at = BASE
    result = await submit(h, seconds=300)
    assert result["metric"]["divergence_detected"] is True
    assert result["intervention"] is None


@pytest.mark.parametrize("context", [None, "unknown_v1"])
async def test_unknown_and_historical_contexts_never_contribute(h, context):
    assert (await submit(h, seconds=299, capture_context=context))["intervention"] is None
    h.clock.now.return_value += timedelta(minutes=5)
    assert (await submit(h, seconds=1, start=BASE + timedelta(minutes=5)))["intervention"] is None


async def test_historical_intention_evidence_cannot_enter_new_activation(h):
    assert (await submit(h, seconds=299))["intervention"] is None
    h.clock.now.return_value += timedelta(seconds=1)
    for area in ("emotional_wellbeing", "social_media"):
        response = await h.client.post(
            "/api/v1/guiding-intentions",
            headers=h.owner.headers,
            json=guiding_payload(area=area, statement_kind="custom_local", statement_key=None),
        )
        assert response.status_code == 201
        h.clock.now.return_value += timedelta(seconds=1)
    h.clock.now.return_value = BASE + timedelta(minutes=11)
    assert (await submit(h, seconds=1, start=BASE + timedelta(minutes=6)))["intervention"] is None
    assert (await submit(h, "video", 1))["intervention"] is None


async def test_owner_evidence_cannot_supply_another_owners_threshold(h):
    other = h.owners[1]
    first = await h.client.post(
        PATH,
        headers=other.headers,
        json=payload(
            window_start=BASE.isoformat(),
            window_end=(BASE + timedelta(minutes=5)).isoformat(),
            observed_duration_seconds=299,
        ),
    )
    assert first.status_code == 201 and first.json()["intervention"] is None
    assert (await submit(h, seconds=1))["intervention"] is None


async def test_general_rule_waits_during_active_work_without_consuming_focus_evidence(h):
    # The submitted window ends at focus start, so storage is valid. It must
    # still not trigger a general intervention while the current phase is work.
    started = await h.client.post(
        "/api/v1/focus-sessions", headers=h.owner.headers, json=focus_payload()
    )
    assert started.status_code == 201, started.text
    assert (await submit(h, seconds=300))["intervention"] is None


async def test_rest_boundary_crossing_is_excluded_in_full(h):
    rest(h, time(12, 2), time(13), 300)
    assert (await submit(h, seconds=299))["intervention"] is None
    h.clock.now.return_value += timedelta(minutes=5)
    assert (await submit(h, seconds=1, start=BASE + timedelta(minutes=5)))["intervention"] is None


async def test_rest_suppression_survives_schedule_change_and_next_night_is_independent(h):
    rest(h)
    assert (await submit(h, seconds=300))["intervention"]
    h.clock.now.return_value += timedelta(seconds=1)
    response = await h.client.patch(
        PREFERENCES, headers=h.owner.headers, json={"rest_start": "12:05:00"}
    )
    assert response.status_code == 200
    h.clock.now.return_value = BASE + timedelta(minutes=11)
    assert (await submit(h, seconds=300, start=BASE + timedelta(minutes=6)))["intervention"] is None
    h.clock.now.return_value = BASE + timedelta(days=1, minutes=11)
    assert (await submit(h, seconds=300, start=BASE + timedelta(days=1, minutes=6)))["intervention"]


async def test_preferences_export_contains_new_configuration(h):
    h.db.bind = None
    result = await h.client.get("/api/v1/profiles/me/export", headers=h.owner.headers)
    assert result.status_code == 200, result.text
    (pref,) = result.json()["data"]["preferences"]
    assert pref["recreational_daily_limit_seconds"] == 300
    assert pref["rest_start"] is pref["rest_end"] is pref["rest_minimum_usage_seconds"] is None
    assert pref["general_rules_valid_from"] is not None
