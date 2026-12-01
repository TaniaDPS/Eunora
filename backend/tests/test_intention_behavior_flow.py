from datetime import timedelta
from types import SimpleNamespace

import pytest

from app.core.config import settings
from app.domain.enums import DetectionContextType, IntentionStatus
from app.domain.taxonomy import ActivityCategory, CategoryTaxonomyVersion
from app.models import Intention, Intervention, UsageMetric
from app.services.detection import DetectionInput
from tests.test_old_metrics import NOW, VERSION, metric_payload
from tests.test_old_metrics import metric_client as metric_client


@pytest.mark.parametrize(
    ("observed_category", "duration", "openings", "should_intervene", "score", "reason"),
    [
        pytest.param("study", 600, 4, False, 0.0, "aligned_category", id="aligned"),
        pytest.param(
            "social", 60, 0, False, 0.1, "category_mismatch_below_threshold", id="below-thresholds"
        ),
        pytest.param(
            "social",
            60,
            3,
            False,
            1.0,
            "category_mismatch_below_threshold",
            id="score-is-not-decision",
        ),
        pytest.param(
            "social", 300, 0, True, 0.5, "category_divergence", id="sufficient-divergence"
        ),
    ],
)
async def test_intention_context_reaches_detector_and_metric_response(
    metric_client: SimpleNamespace,
    observed_category: str,
    duration: int,
    openings: int,
    should_intervene: bool,
    score: float,
    reason: str,
) -> None:
    h = metric_client
    payload = metric_payload(
        NOW,
        intention_id=str(h.intention.id),
        observed_category=observed_category,
        observed_duration_seconds=duration,
        opening_count=openings,
    )

    response = await h.client.post("/api/v1/usage-metrics", json=payload)

    assert response.status_code == 201
    body = response.json()
    assert body["replayed"] is False
    h.strategy.evaluate.assert_called_once_with(
        DetectionInput(
            declared_category=ActivityCategory.STUDY,
            observed_category=ActivityCategory(observed_category),
            window_duration_seconds=600,
            observed_duration_seconds=duration,
            planned_duration_seconds=10_800,
            opening_count=openings,
            context_type=DetectionContextType.INTENTION,
            context_is_valid=True,
            category_taxonomy_version=CategoryTaxonomyVersion.PROVISIONAL_V1,
            window_start=NOW - timedelta(minutes=10),
            time_zone="UTC",
        )
    )
    lookups = [
        call.args[0]
        for call in h.db.scalar.await_args_list
        if call.args[0].column_descriptions[0]["expr"] is Intention
    ]
    assert len(lookups) == 1
    assert lookups[0].compile().params == {
        "id_1": h.intention.id,
        "profile_id_1": h.profile.id,
    }
    metric = body["metric"]
    assert metric["client_metric_id"] == payload["client_metric_id"]
    assert metric["intention_id"] == str(h.intention.id)
    assert metric["focus_session_id"] is None
    assert metric["context_type"] == "intention"
    assert metric["declared_category"] == "study"
    assert metric["observed_category"] == observed_category
    assert metric["category_taxonomy_version"] == VERSION
    assert metric["window_duration_seconds"] == 600
    assert metric["observed_duration_seconds"] == duration
    assert metric["planned_duration_seconds"] == 10_800
    assert metric["opening_count"] == openings
    assert metric["divergence_detected"] is should_intervene
    assert metric["detection_score"] == score
    assert metric["detection_reason"] == reason
    assert metric["strategy_name"] == settings.detection_strategy_name
    assert metric["strategy_version"] == settings.detection_strategy_version
    stored = h.db.add.call_args_list[0].args[0]
    assert isinstance(stored, UsageMetric)
    assert str(stored.id) == metric["id"]
    assert stored.intention_id == h.intention.id
    assert stored.divergence_detected is should_intervene
    assert stored.detection_score == score
    assert stored.detection_reason == reason
    h.db.flush.assert_awaited_once_with()
    h.db.commit.assert_awaited_once_with()

    if should_intervene:
        intervention = body["intervention"]
        assert intervention["intention_id"] == metric["intention_id"]
        assert intervention["usage_metric_id"] == metric["id"]
        assert intervention["score"] == metric["detection_score"]
        assert intervention["reason_code"] == metric["detection_reason"]
        assert intervention["strategy_name"] == metric["strategy_name"]
        assert intervention["strategy_version"] == metric["strategy_version"]
        assert intervention["status"] == "pending"
        assert intervention["message"]
        assert intervention["explanation"]
        stored_intervention = h.db.add.call_args_list[1].args[0]
        assert isinstance(stored_intervention, Intervention)
        assert str(stored_intervention.id) == intervention["id"]
        assert stored_intervention.usage_metric_id == stored.id
        assert stored_intervention.intention_id == h.intention.id
        assert h.db.add.call_count == 2
        assert [call.args[0] for call in h.db.refresh.await_args_list] == [
            stored,
            stored_intervention,
        ]
    else:
        assert body["intervention"] is None
        h.db.add.assert_called_once_with(stored)
        h.db.refresh.assert_awaited_once_with(stored)


@pytest.mark.parametrize(
    ("context_state", "planned_seconds"),
    [
        ("none", None),
        ("no_end", None),
        ("cancelled", 10_800),
        ("ends_at_window_start", 6_600),
        ("starts_at_window_end", 3_600),
    ],
)
async def test_current_metric_with_insufficient_intention_context_is_safe(
    metric_client: SimpleNamespace, context_state: str, planned_seconds: int | None
) -> None:
    h = metric_client
    changes = {}
    if context_state == "none":
        h.db.scalar.side_effect = [h.profile.id, h.consent, None, None, None]
    else:
        changes["intention_id"] = str(h.intention.id)
        if context_state == "no_end":
            h.intention.ends_at = None
        elif context_state == "cancelled":
            h.intention.status = IntentionStatus.CANCELLED
        elif context_state == "ends_at_window_start":
            h.intention.ends_at = NOW - timedelta(minutes=10)
        else:
            h.intention.starts_at = NOW

    response = await h.client.post("/api/v1/usage-metrics", json=metric_payload(NOW, **changes))

    assert response.status_code == 201
    body = response.json()
    assert body["replayed"] is False
    assert body["intervention"] is None
    context_type = (
        DetectionContextType.NONE if context_state == "none" else DetectionContextType.INTENTION
    )
    declared_category = None if context_state == "none" else ActivityCategory.STUDY
    h.strategy.evaluate.assert_called_once_with(
        DetectionInput(
            declared_category=declared_category,
            observed_category=ActivityCategory.SOCIAL,
            window_duration_seconds=600,
            observed_duration_seconds=600,
            planned_duration_seconds=planned_seconds,
            opening_count=4,
            context_type=context_type,
            context_is_valid=False,
            category_taxonomy_version=CategoryTaxonomyVersion.PROVISIONAL_V1,
            window_start=NOW - timedelta(minutes=10),
            time_zone="UTC",
        )
    )
    metric = body["metric"]
    assert metric["intention_id"] == changes.get("intention_id")
    assert metric["context_type"] == context_type
    assert metric["declared_category"] == declared_category
    assert metric["planned_duration_seconds"] == planned_seconds
    assert metric["divergence_detected"] is False
    assert metric["detection_score"] == 0.0
    assert metric["detection_reason"] == "insufficient_context"
    assert metric["strategy_name"] == settings.detection_strategy_name
    assert metric["strategy_version"] == settings.detection_strategy_version
    stored = h.db.add.call_args.args[0]
    assert isinstance(stored, UsageMetric)
    assert stored.intention_id == (None if context_state == "none" else h.intention.id)
    assert stored.divergence_detected is False
    assert stored.detection_score == 0.0
    assert stored.detection_reason == "insufficient_context"
    h.db.add.assert_called_once_with(stored)
    h.db.flush.assert_awaited_once_with()
    h.db.commit.assert_awaited_once_with()
    h.db.refresh.assert_awaited_once_with(stored)
    if context_state == "none":
        assert all(
            call.args[0].column_descriptions[0]["expr"] is not Intention
            for call in h.db.scalar.await_args_list
        )


async def test_tolerated_duration_over_window_is_stored_without_false_divergence(metric_client):
    h = metric_client
    # The public contract tolerates one second; neither backend may treat it as
    # valid evidence when BE-S16 excludes it from the feature contract.
    response = await h.client.post(
        "/api/v1/usage-metrics",
        json=metric_payload(NOW, intention_id=str(h.intention.id), observed_duration_seconds=601),
    )
    assert response.status_code == 201
    body = response.json()
    assert body["metric"]["observed_duration_seconds"] == 601
    assert body["metric"]["divergence_detected"] is False
    assert body["metric"]["detection_score"] == 0.0
    assert body["metric"]["detection_reason"] == "insufficient_context"
    assert body["intervention"] is None
    stored = h.db.add.call_args.args[0]
    assert stored.feature_snapshot is None
    assert stored.feature_exclusion_reason == "invalid_features"


async def test_malformed_strategy_result_is_persisted_as_unavailable_without_intervention(
    metric_client, caplog
):
    from app.services.detection import SafeDetectionStrategy
    from tests.test_detection import ReplacementStrategy

    class BrokenStrategy(ReplacementStrategy):
        def evaluate(self, features):
            result = super().evaluate(features)
            object.__setattr__(result, "should_intervene", "false")
            object.__setattr__(result, "message", "PRIVATE_RESULT_TEXT")
            return result

    h = metric_client
    h.strategy.evaluate.side_effect = SafeDetectionStrategy(BrokenStrategy()).evaluate
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )
    assert response.status_code == 201
    body = response.json()
    assert body["intervention"] is None
    assert body["metric"]["divergence_detected"] is False
    assert body["metric"]["detection_score"] == 0.0
    assert body["metric"]["detection_reason"] == "strategy_unavailable"
    stored = h.db.add.call_args.args[0]
    assert stored.feature_snapshot is not None
    assert stored.feature_exclusion_reason is None
    assert stored.strategy_name == "replacement"
    h.db.add.assert_called_once_with(stored)
    h.db.commit.assert_awaited_once()
    assert "PRIVATE_RESULT_TEXT" not in response.text + caplog.text


async def test_invalid_stored_preference_zone_suppresses_only_intervention(metric_client):
    from datetime import time

    h = metric_client
    preference = h.db.get.return_value
    preference.time_zone = "Private/Invalid"
    preference.quiet_start = time(22, 0)
    preference.quiet_end = time(7, 0)
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )
    assert response.status_code == 201
    body = response.json()
    assert body["metric"]["divergence_detected"] is True
    assert body["metric"]["detection_score"] == 1.0
    assert body["metric"]["detection_reason"] == "category_divergence"
    assert body["intervention"] is None
    stored = h.db.add.call_args.args[0]
    assert stored.feature_exclusion_reason == "invalid_features"
    assert stored.feature_snapshot is None
    h.db.add.assert_called_once()


@pytest.mark.parametrize(
    ("state", "expected"),
    [
        ("active", True),
        ("completed", True),
        ("abandoned", False),
        ("outside_start", False),
        ("outside_end", False),
        ("invalid_plan", False),
    ],
)
async def test_focus_context_state_and_full_window_control_detection(
    metric_client, state, expected
):
    from app.domain.enums import FocusOutcome
    from app.models import FocusSession

    h = metric_client
    focus = FocusSession(
        id=h.intention.id,
        profile_id=h.profile.id,
        category="study",
        category_taxonomy_version=VERSION,
        started_at=NOW - timedelta(hours=2),
        planned_duration_seconds=10800,
        outcome=FocusOutcome.ACTIVE,
    )
    if state == "completed":
        focus.outcome, focus.ended_at = FocusOutcome.COMPLETED, NOW
    elif state == "abandoned":
        focus.outcome = FocusOutcome.ABANDONED
    elif state == "outside_start":
        focus.started_at = NOW - timedelta(minutes=5)
    elif state == "outside_end":
        focus.ended_at = NOW - timedelta(seconds=1)
    elif state == "invalid_plan":
        focus.planned_duration_seconds, focus.ended_at = 0, NOW
    h.db.scalar.side_effect = [h.profile.id, h.consent, None, focus, None, None, 0]
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, focus_session_id=str(focus.id))
    )
    assert response.status_code == 201
    body = response.json()
    assert body["metric"]["divergence_detected"] is expected
    assert (body["intervention"] is not None) is expected
    assert body["metric"]["detection_reason"] == (
        "category_divergence" if expected else "insufficient_context"
    )
    stored = h.db.add.call_args_list[0].args[0]
    assert (stored.feature_snapshot is not None) is expected
    if not expected:
        assert stored.feature_exclusion_reason in {"invalid_context", "invalid_features"}
