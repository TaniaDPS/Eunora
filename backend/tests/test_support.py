from datetime import UTC, datetime, time, timedelta
from uuid import uuid4

import pytest

from app.core.config import settings
from app.domain.enums import FocusOutcome, InterventionStatus
from app.models import FocusEvent, FocusSession, InterventionPreference
from tests.test_goals import create_goal
from tests.test_goals import h as h
from tests.test_guiding_intentions import payload as intention_payload
from tests.test_owner_isolation import owners_client as owners_client
from tests.test_personal_messages import create as create_message

PATH = "/api/v1/support/context"


def preferences(h, **changes):
    row = h.store.get(InterventionPreference, h.owner.profile_id)
    if row is None:
        row = InterventionPreference(profile_id=h.owner.profile_id)
        h.store.add(row)
    for name, value in changes.items():
        setattr(row, name, value)
    h.store.commit()
    return row


async def request(h, **body):
    response = await h.client.post(PATH, headers=h.owner.headers, json={"trigger": "start", **body})
    assert response.status_code == 200, response.text
    return response.json()


async def test_selection_ranks_relations_excludes_inactive_context_and_other_owner(h):
    preferences(h)
    goal = await create_goal(h)
    other_goal = await create_goal(h)
    intention = (
        await h.client.post(
            "/api/v1/guiding-intentions", headers=h.owner.headers, json=intention_payload()
        )
    ).json()
    general = await create_message(h, triggers=["start"])
    related_intention = await create_message(h, triggers=["start"], intention_id=intention["id"])
    related_goal = await create_message(h, triggers=["start"], goal_id=goal["id"])
    both = await create_message(
        h, triggers=["start"], goal_id=goal["id"], intention_id=intention["id"]
    )
    for options in (
        {"active": False},
        {"goal_id": other_goal["id"]},
        {"triggers": ["intervention"]},
    ):
        await create_message(h, **{"triggers": ["start"], **options})
    await create_message(h, triggers=["start"], headers=h.owners[1].headers)
    excluded = []
    commits = h.db.commit.call_count
    for expected in (both, related_goal, related_intention, general):
        result = await request(h, goal_id=goal["id"], excluded_message_ids=excluded)
        assert result["message"]["id"] == expected["id"]
        assert result["message_origin"] == "user" and result["message_trigger"] == "start"
        excluded.append(expected["id"])
    assert (await request(h, goal_id=goal["id"], excluded_message_ids=excluded))["message"] is None
    assert h.db.commit.call_count == commits


async def test_old_intention_archived_goal_edit_and_deactivation_are_respected(h):
    preferences(h)
    goal = await create_goal(h)
    intention = (
        await h.client.post(
            "/api/v1/guiding-intentions", headers=h.owner.headers, json=intention_payload()
        )
    ).json()
    message = await create_message(h, triggers=["start"], intention_id=intention["id"])
    await h.client.post(
        "/api/v1/guiding-intentions", headers=h.owner.headers, json=intention_payload()
    )
    assert (await request(h))["message"] is None
    url = "/api/v1/personal-messages/" + message["id"]
    assert (
        await h.client.patch(
            url,
            headers=h.owner.headers,
            json={"intention_id": None, "content": "Texto actualizado"},
        )
    ).status_code == 200
    assert (await request(h))["message"]["content"] == "Texto actualizado"
    assert (
        await h.client.patch(url, headers=h.owner.headers, json={"active": False})
    ).status_code == 200
    assert (await request(h))["message"] is None
    assert (
        await h.client.delete(f"/api/v1/goals/{goal['id']}", headers=h.owner.headers)
    ).status_code == 204
    assert (
        await h.client.post(
            PATH, headers=h.owner.headers, json={"trigger": "start", "goal_id": goal["id"]}
        )
    ).status_code == 409


@pytest.mark.parametrize(
    "changes",
    [
        {"suggestions_enabled": False},
        {"support_style": "disabled"},
        {"max_per_24_hours": 0},
        {"paused_until": datetime.now(UTC) + timedelta(days=1)},
        {"quiet_start": time(0), "quiet_end": time(23, 59, 59)},
    ],
)
async def test_preferences_suppress_personal_message_and_rule_suggestion(h, changes):
    preferences(h, **changes)
    await create_message(h, triggers=["start"])
    result = await request(h)
    assert result["message"] is None and result["message_reason"] == "preferences_disabled"
    assert result["recommendation"]["focus_minutes"] is None
    assert result["recommendation"]["break_minutes"] is None


async def test_start_does_not_require_enabled_deviation_or_usage_consent(h):
    preferences(h, intention_deviation_enabled=False)
    message = await create_message(h, triggers=["start"])
    response = await h.client.post(
        "/api/v1/privacy/consent-events",
        headers=h.owner.headers,
        json={
            "consent_type": "usage_metrics_processing",
            "action": "revoked",
            "notice_version": settings.usage_metrics_notice_version,
        },
    )
    assert response.status_code == 201
    assert (await request(h))["message"]["id"] == message["id"]


async def test_intervention_and_deviation_use_real_owned_source_and_no_finalized_context(h):
    preferences(h)
    metric = h.owner.metric
    metric.divergence_detected = True
    metric.coverage_complete = True
    metric.observed_duration_seconds = 900
    metric.window_duration_seconds = 1800
    metric.window_start = metric.window_end - timedelta(minutes=30)
    h.owner.intervention.status = InterventionStatus.PENDING
    h.owner.intervention.responded_at = None
    h.store.commit()
    drift = await create_message(h, triggers=["intention_deviation"])
    common = await create_message(h, triggers=["intervention"])
    await create_message(h, triggers=["start"])
    context = {"trigger": "intervention", "intervention_id": str(h.owner.intervention_id)}
    result = await request(h, **context)
    assert result["message"]["id"] == drift["id"]
    assert result["message_trigger"] == "intention_deviation"
    assert result["recommendation"]["break_minutes"] == 3
    assert result["recommendation"]["origin"] == "rules"
    preferences(h, intention_deviation_enabled=False)
    assert (await request(h, **context))["message"]["id"] == common["id"]
    assert (await request(h, **{**context, "trigger": "intention_deviation"}))["message"] is None
    metric.coverage_complete = False
    h.store.commit()
    assert (await request(h, **context))["recommendation"]["break_minutes"] is None
    h.owner.intervention.status = InterventionStatus.ACCEPTED
    h.store.commit()
    assert (await request(h, **context))["message"] is None
    for intervention_id in (str(h.owners[1].intervention_id), str(uuid4())):
        response = await h.client.post(
            PATH, headers=h.owner.headers, json={**context, "intervention_id": intervention_id}
        )
        assert response.status_code == 404


async def test_revoked_processing_consent_suppresses_intervention_context(h):
    preferences(h)
    h.owner.intervention.status = InterventionStatus.PENDING
    h.store.commit()
    await create_message(h)
    await h.client.post(
        "/api/v1/privacy/consent-events",
        headers=h.owner.headers,
        json={
            "consent_type": "usage_metrics_processing",
            "action": "revoked",
            "notice_version": settings.usage_metrics_notice_version,
        },
    )
    result = await request(h, trigger="intervention", intervention_id=str(h.owner.intervention_id))
    assert result["message"] is None and result["message_reason"] == "context_unavailable"


def add_focus(store, profile_id, start, work_minutes, *, known=True):
    focus = FocusSession(
        id=uuid4(),
        profile_id=profile_id,
        category="study",
        category_taxonomy_version="categories-provisional-v1",
        planned_duration_seconds=3600,
        timing_version="focus-v1" if known else None,
        started_at=start,
        ended_at=start + timedelta(minutes=work_minutes + 15),
        outcome=FocusOutcome.COMPLETED,
    )
    store.add(focus)
    store.flush()
    if known:
        for sequence, (minutes, phase, action) in enumerate(
            [
                (0, "work", "start"),
                (10, "paused_work", "pause"),
                (15, "work", "resume"),
                (work_minutes + 15, "ended", "completed"),
            ],
            1,
        ):
            store.add(
                FocusEvent(
                    profile_id=profile_id,
                    focus_session_id=focus.id,
                    sequence=sequence,
                    client_event_id=uuid4(),
                    phase_after=phase,
                    action=action,
                    occurred_at=start + timedelta(minutes=minutes),
                    payload_fingerprint="a" * 64,
                )
            )
    store.commit()


async def test_focus_rule_requires_real_known_sessions_on_independent_dates(h):
    preferences(h)
    now = datetime.now(UTC).replace(hour=10, minute=0, second=0, microsecond=0)
    for index, minutes in enumerate((20, 25, 30)):
        add_focus(h.store, h.owner.profile_id, now - timedelta(days=index + 1), minutes)
        if index < 2:
            result = (await request(h))["recommendation"]
            assert result["focus_minutes"] is None
    add_focus(h.store, h.owner.profile_id, now - timedelta(days=4), 50, known=False)
    add_focus(h.store, h.owners[1].profile_id, now - timedelta(days=4), 60)
    result = (await request(h))["recommendation"]
    assert result["focus_minutes"] == 25 and result["break_minutes"] == 5
    assert result["sample_size"] == 3 and result["observed_days"] == 3
    assert result["source"] == "focus_events" and result["origin"] == "rules"
    assert result["version"] == "support-rules-v1"
    assert "aprendida" in result["reason"]


async def test_three_sessions_on_one_date_do_not_supply_independent_day_evidence(h):
    preferences(h)
    base = (datetime.now(UTC) - timedelta(days=2)).replace(hour=8, minute=0)
    for hours in (0, 2, 4):
        add_focus(h.store, h.owner.profile_id, base + timedelta(hours=hours), 25)
    result = (await request(h))["recommendation"]
    assert result["sample_size"] == 3 and result["observed_days"] == 1
    assert result["focus_minutes"] is None and result["break_minutes"] is None


async def test_foreign_goal_and_invalid_payload_are_rejected_without_private_echo(h):
    preferences(h)
    for body in (
        {"trigger": "start", "note": "PRIVATE_TEXT"},
        {"trigger": "intervention"},
        {"trigger": "start", "intervention_id": str(h.owner.intervention_id)},
        {"trigger": "start", "excluded_message_ids": [str(uuid4()) for _ in range(101)]},
    ):
        response = await h.client.post(PATH, headers=h.owner.headers, json=body)
        assert response.status_code == 422 and "PRIVATE_TEXT" not in response.text
    own_goal = await create_goal(h)
    response = await h.client.post(
        PATH, headers=h.owners[1].headers, json={"trigger": "start", "goal_id": own_goal["id"]}
    )
    assert response.status_code == 404
