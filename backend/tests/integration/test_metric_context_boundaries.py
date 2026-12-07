from datetime import timedelta
from uuid import UUID

import pytest
from sqlalchemy import select

from app.domain.enums import FocusOutcome
from app.models import FocusSession, Intention, UsageMetric
from tests.integration.test_old_metrics import (
    authorization,
    metric_payload,
)
from tests.integration.test_old_metrics import owned_context as owned_context

pytestmark = pytest.mark.integration


@pytest.mark.parametrize("context_kind", ["intention", "focus_session"])
@pytest.mark.parametrize(
    ("boundary", "expected_valid"),
    [
        ("exact", True),
        ("inside", True),
        ("outside_start_by_second", False),
        ("outside_end_by_second", False),
        ("one_second_overlap_at_start", False),
        ("one_second_overlap_at_end", False),
    ],
)
async def test_metric_requires_full_context_containment(
    client,
    session_factory,
    owned_context,
    context_kind,
    boundary,
    expected_valid,
) -> None:
    h = owned_context
    window_start = h.now - timedelta(minutes=10)
    window_end = h.now

    if boundary == "exact":
        context_start = window_start
        context_end = window_end
    elif boundary == "inside":
        context_start = window_start - timedelta(hours=1)
        context_end = window_end + timedelta(hours=1)
    elif boundary == "outside_start_by_second":
        context_start = window_start + timedelta(seconds=1)
        context_end = window_end
    elif boundary == "outside_end_by_second":
        context_start = window_start
        context_end = window_end - timedelta(seconds=1)
    elif boundary == "one_second_overlap_at_start":
        context_start = window_end - timedelta(seconds=1)
        context_end = window_end + timedelta(hours=1)
    else:
        context_start = window_start - timedelta(hours=1)
        context_end = window_start + timedelta(seconds=1)

    async with session_factory() as db:
        if context_kind == "intention":
            intention = await db.get(Intention, UUID(h.intention_id))
            assert intention is not None

            intention.starts_at = context_start
            intention.ends_at = context_end
            context_id = h.intention_id

        else:
            focus = await db.get(FocusSession, UUID(h.focus_session_id))
            assert focus is not None

            focus.started_at = context_start
            focus.ended_at = context_end
            focus.planned_duration_seconds = int((context_end - context_start).total_seconds())
            focus.outcome = FocusOutcome.COMPLETED
            context_id = h.focus_session_id

        await db.commit()

    payload = metric_payload(
        window_end,
        **{context_kind + "_id": context_id},
    )

    response = await client.post(
        "/api/v1/usage-metrics",
        headers=authorization(h.token),
        json=payload,
    )

    assert response.status_code == 201

    body = response.json()
    metric = body["metric"]

    # Nunca se recorta matemáticamente la duración observada.
    assert metric["observed_duration_seconds"] == 600
    assert metric["window_duration_seconds"] == 600

    if expected_valid:
        assert metric["detection_reason"] == "category_divergence"
        assert metric["divergence_detected"] is True
    else:
        assert metric["detection_reason"] == "insufficient_context"
        assert metric["divergence_detected"] is False
        assert body["intervention"] is None


@pytest.mark.parametrize("context_kind", ["intention", "focus_session"])
async def test_duration_tolerance_never_persists_false_rule_intervention(
    client, session_factory, owned_context, context_kind
):
    h = owned_context
    payload = metric_payload(
        h.now,
        **{context_kind + "_id": getattr(h, context_kind + "_id")},
        observed_duration_seconds=601,
    )
    created = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=payload
    )
    if context_kind == "focus_session":
        assert created.status_code == 409
        async with session_factory() as db:
            assert (
                await db.scalar(
                    select(UsageMetric.id).where(UsageMetric.profile_id == h.profile_id)
                )
                is None
            )
        return

    assert created.status_code == 201
    body = created.json()
    assert body["intervention"] is None
    async with session_factory() as db:
        stored = await db.get(UsageMetric, UUID(body["metric"]["id"]))
        assert stored is not None
        assert stored.observed_duration_seconds == 601
        assert stored.window_duration_seconds == 600
        assert stored.divergence_detected is False
        assert stored.detection_score == 0.0
        assert stored.detection_reason == "insufficient_context"
        assert stored.strategy_name == "rules"
        assert stored.feature_snapshot is None
        assert stored.feature_exclusion_reason == "invalid_features"
    replay = await client.post(
        "/api/v1/usage-metrics", headers=authorization(h.token), json=payload
    )
    assert replay.status_code == 200
    assert replay.json() == {**body, "replayed": True}
