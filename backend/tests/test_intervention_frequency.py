"""BE-10: effective quotas, partial writes, history and delivery stay consistent."""

from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
from sqlalchemy import select

from app.models import Intervention, InterventionPreference, UsageMetric
from app.schemas.mvp import InterventionPreferencePatch, InterventionPreferenceUpdate
from app.services.metrics import _intervention_count_if_allowed
from tests.test_general_usage_rules import BASE, PREFERENCES, rest, submit
from tests.test_general_usage_rules import h as h
from tests.test_guiding_intentions import payload as activation_payload
from tests.test_intervention_delivery import eligible
from tests.test_owner_isolation import owners_client as owners_client


def test_balanced_schema_defaults():
    assert InterventionPreferenceUpdate().max_per_24_hours == 2
    assert InterventionPreferencePatch().max_per_24_hours == 2


@pytest.mark.parametrize(
    "age,allowed", [(timedelta(hours=24), False), (timedelta(hours=24, microseconds=1), True)]
)
async def test_quota_expires_at_rolling_boundary_without_midnight_reset(h, age, allowed):
    now = BASE + timedelta(days=1, hours=1)
    h.pref.max_per_24_hours = 1
    h.owner.intervention.generated_at = now - age
    h.store.commit()
    count_if_allowed = await _intervention_count_if_allowed(h.db, h.owner.profile_id, h.pref, now)
    assert (count_if_allowed is not None) is allowed


async def test_orm_default_on_profile_preferences(owners_client):
    h = owners_client
    owner = h.owners[0]
    h.store.delete(h.store.get(InterventionPreference, owner.profile_id))
    h.store.flush()
    h.store.add(InterventionPreference(profile_id=owner.profile_id))
    h.store.commit()
    result = await h.client.get(PREFERENCES, headers=owner.headers)
    assert result.json()["max_per_24_hours"] == 2


@pytest.mark.parametrize("method", ["PUT", "PATCH"])
@pytest.mark.parametrize(
    "requested,effective", [(0, 0), (1, 1), (2, 2), (3, 3), (4, 4), (6, 4), (20, 4)]
)
async def test_frequency_only_preserves_all_other_fields_and_owner(
    owners_client, method, requested, effective
):
    h = owners_client
    owner, other = h.owners
    headers = owner.headers
    activation = activation_payload()
    assert (
        await h.client.post("/api/v1/guiding-intentions", headers=headers, json=activation)
    ).status_code == 201
    controls = {
        "suggestions_enabled": False,
        "intention_deviation_enabled": False,
        "support_style": "disabled",
        "notifications_enabled": True,
        "paused_until": (datetime.now(UTC) + timedelta(days=1)).isoformat(),
        "quiet_start": "22:00:00",
        "quiet_end": "08:00:00",
        "time_zone": "America/Santiago",
        "recreational_daily_limit_seconds": 777,
        "rest_start": "23:00:00",
        "rest_end": "07:00:00",
        "rest_minimum_usage_seconds": 345,
    }
    assert (await h.client.patch(PREFERENCES, headers=headers, json=controls)).status_code == 200
    h.store.expire_all()  # Compare SQLite's persisted timestamp representation on both reads.
    before = (await h.client.get(PREFERENCES, headers=headers)).json()
    other_before = (await h.client.get(PREFERENCES, headers=other.headers)).json()
    consents = (await h.client.get("/api/v1/privacy/consents", headers=headers)).json()
    current = (await h.client.get("/api/v1/guiding-intentions/current", headers=headers)).json()
    for _ in range(2):
        result = await h.client.request(
            method, PREFERENCES, headers=headers, json={"max_per_24_hours": requested}
        )
        assert result.status_code == 200, result.text
        assert result.json() == {
            **before,
            "max_per_24_hours": effective,
            "updated_at": result.json()["updated_at"],
        }
        h.store.expire_all()
        assert h.store.get(InterventionPreference, owner.profile_id).max_per_24_hours == effective
    assert (await h.client.get(PREFERENCES, headers=other.headers)).json() == other_before
    assert (await h.client.get("/api/v1/privacy/consents", headers=headers)).json() == consents
    assert (
        await h.client.get("/api/v1/guiding-intentions/current", headers=headers)
    ).json() == current
    assert (
        await h.client.post("/api/v1/guiding-intentions", headers=headers, json=activation)
    ).status_code == 200
    assert (await h.client.get(PREFERENCES, headers=headers)).json()[
        "max_per_24_hours"
    ] == effective


@pytest.mark.parametrize("stored,effective", [(0, 0), (1, 1), (3, 3), (5, 4), (8, 4), (20, 4)])
async def test_custom_limit_reads_and_unrelated_patches_do_not_rewrite_storage(
    owners_client, stored, effective
):
    h = owners_client
    owner = h.owners[0]
    pref = h.store.get(InterventionPreference, owner.profile_id)
    pref.max_per_24_hours = stored
    h.store.commit()
    for response in (
        await h.client.get(PREFERENCES, headers=owner.headers),
        await h.client.patch(
            PREFERENCES, headers=owner.headers, json={"support_style": "practical"}
        ),
    ):
        assert response.status_code == 200, response.text
        assert response.json()["max_per_24_hours"] == effective
    h.store.refresh(pref)
    assert pref.max_per_24_hours == stored


@pytest.mark.parametrize("frequency,limit", [("frequent", 4), ("balanced", 2), ("calm", 1)])
async def test_initial_activation_explicit_frequency(owners_client, frequency, limit):
    h = owners_client
    owner = h.owners[0]
    result = await h.client.post(
        "/api/v1/guiding-intentions",
        headers=owner.headers,
        json=activation_payload(suggestion_frequency=frequency),
    )
    assert result.status_code == 201
    assert (await h.client.get(PREFERENCES, headers=owner.headers)).json()[
        "max_per_24_hours"
    ] == limit


@pytest.mark.parametrize("area", ["social_media", "rest"])
async def test_lowering_quota_retains_global_history_and_pending_delivery(h, area):
    if area == "rest":
        rest(h)
    # Two prior strategies consume the same rolling quota as the next BE-9 decision.
    first = h.owner.intervention
    first.generated_at = BASE
    prior_metric = UsageMetric(
        **{
            column.name: getattr(h.owner.metric, column.name)
            for column in UsageMetric.__table__.columns
        }
    )
    prior_metric.id = uuid4()
    prior_metric.client_metric_id = uuid4()
    h.store.add(prior_metric)
    h.store.flush()
    second = Intervention(
        id=uuid4(),
        profile_id=h.owner.profile_id,
        usage_metric_id=prior_metric.id,
        strategy_name="rules",
        strategy_version="rules-session-v1",
        score=1.0,
        reason_code="session_offtask_threshold",
        message="Pause",
        explanation="Accumulated evidence",
        generated_at=BASE,
    )
    h.store.add(second)
    h.store.commit()
    before = list(
        h.store.scalars(
            select(Intervention.id).where(Intervention.profile_id == h.owner.profile_id)
        )
    )
    saved = await h.client.patch(PREFERENCES, headers=h.owner.headers, json={"max_per_24_hours": 2})
    assert saved.status_code == 200
    result = await submit(h, seconds=300)
    assert result["metric"]["divergence_detected"] is True
    assert result["intervention"] is None
    assert (
        list(
            h.store.scalars(
                select(Intervention.id).where(Intervention.profile_id == h.owner.profile_id)
            )
        )
        == before
    )
    # Existing recent BE-3 candidates remain eligible even with no generation quota.
    first.generated_at = BASE - timedelta(days=2)
    second.generated_at = BASE - timedelta(days=2)
    h.store.commit()
    h.clock.now.return_value += timedelta(minutes=5)
    alert = (await submit(h, "video", 300, start=BASE + timedelta(minutes=5)))["intervention"]
    assert alert
    await h.client.patch(PREFERENCES, headers=h.owner.headers, json={"max_per_24_hours": 1})
    assert (await eligible(h, alert)).status_code == 200
    await h.client.patch(PREFERENCES, headers=h.owner.headers, json={"max_per_24_hours": 0})
    assert (await eligible(h, alert)).status_code == 404
