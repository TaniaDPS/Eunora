"""Synthetic extraction cases; no Railway or real user data."""

from contextlib import nullcontext
from datetime import timedelta
from unittest.mock import AsyncMock
from uuid import uuid4

import pytest
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.enums import ConsentAction, ConsentType, FeedbackRating, InterventionStatus
from app.ml.acceptance import SourceRegistry, acceptance_label
from app.ml.dataset import FeatureRecord, validate_feature_snapshot
from app.models import (
    AgendaItem,
    ConsentEvent,
    Goal,
    GoalTask,
    Habit,
    InterventionFeedback,
    InterventionResponseEvent,
)
from app.services.acceptance_dataset import AcceptanceExclusion, iter_acceptance_rows
from app.services.training_dataset import iter_candidate_rows
from tests.acceptance_support import PSEUDO, acceptance_entities, registry_for
from tests.dataset_support import AS_OF, CAPTURED
from tests.test_training_dataset import store as store


@pytest.fixture
def fixture(store):
    e = acceptance_entities()
    store.add_all([e.profile, *e.consents, e.intention, e.metric, e.intervention, e.response])
    store.commit()
    e.db = AsyncMock(spec=AsyncSession)
    for name in ("execute", "scalar", "scalars", "get"):
        getattr(e.db, name).side_effect = getattr(store, name)
    e.db.no_autoflush = nullcontext()
    e.store = store
    return e


async def extract(e, **kwargs):
    e.store.commit()
    return [
        item
        async for item in iter_acceptance_rows(
            e.db,
            PSEUDO,
            as_of=AS_OF,
            registry=kwargs.pop("registry", registry_for(e)),
            data_origin=kwargs.pop("data_origin", "synthetic"),
            **kwargs,
        )
    ]


@pytest.mark.parametrize(
    "status,label",
    [
        (InterventionStatus.ACCEPTED, 1),
        (InterventionStatus.REJECTED, 0),
        (InterventionStatus.INTENTIONAL_USE, 0),
        (InterventionStatus.DISMISSED, None),
        (InterventionStatus.PENDING, None),
        (InterventionStatus.POSTPONED, None),
    ],
)
def test_explicit_acceptance_is_distinct_from_utility(status, label):
    e = acceptance_entities()
    e.intervention.status = e.response.action = status
    if status == InterventionStatus.POSTPONED:
        e.intervention.postponed_until = e.response.postponed_until = CAPTURED + timedelta(
            minutes=10
        )
    assert acceptance_label(e.intervention, [e.response], as_of=AS_OF) == label


def test_postponed_then_conclusive_and_incompatible_history():
    e = acceptance_entities()
    postponed = InterventionResponseEvent(
        profile_id=e.profile.id,
        intervention_id=e.intervention.id,
        action=InterventionStatus.POSTPONED,
        responded_at=CAPTURED + timedelta(seconds=1),
        postponed_until=CAPTURED + timedelta(seconds=30),
    )
    assert acceptance_label(e.intervention, [postponed, e.response], as_of=AS_OF) == 1
    postponed.postponed_until = CAPTURED + timedelta(minutes=5)
    assert acceptance_label(e.intervention, [postponed, e.response], as_of=AS_OF) is None
    postponed.action = InterventionStatus.REJECTED
    postponed.postponed_until = None
    assert acceptance_label(e.intervention, [postponed, e.response], as_of=AS_OF) is None
    assert acceptance_label(e.intervention, [], as_of=AS_OF) is None
    assert acceptance_label(e.intervention, [e.response, e.response], as_of=AS_OF) is None


async def test_success_and_feedback_does_not_relabel(fixture):
    e = fixture
    e.store.add(
        InterventionFeedback(
            profile_id=e.profile.id,
            intervention_id=e.intervention.id,
            rating=FeedbackRating.INCORRECT,
            false_positive=True,
        )
    )
    results = await extract(e, batch_size=1)
    assert len(results) == 1 and results[0].row.intervention_accepted == 1
    wire = results[0].row.to_dict()
    assert (
        not {"is_divergent", "detection_score", "divergence_detected", "status", "rating"}
        & wire.keys()
    )
    assert str(e.profile.id) not in str(wire) and str(e.metric.id) not in str(wire)
    e.db.commit.assert_not_called()
    e.db.flush.assert_not_called()


async def test_synced_content_is_excluded_from_model_datasets(fixture):
    e = fixture

    async def training():
        return [
            result.row.to_dict()
            async for result in iter_candidate_rows(e.db, PSEUDO, as_of=AS_OF)
            if result.row is not None
        ]

    before_training = await training()
    before_acceptance = [result.row.to_dict() for result in await extract(e)]
    assert before_training and before_acceptance
    shared = {
        "profile_id": e.profile.id,
        "label_kind": "custom_local",
        "creation_fingerprint": "0" * 64,
    }
    goal = Goal(
        client_goal_id=uuid4(),
        title="Private Goal Title",
        category="study",
        timeframe_mode="date",
        timeframe_date=AS_OF.date(),
        **shared,
    )
    e.store.add(goal)
    e.store.flush()
    e.store.add_all(
        [
            GoalTask(goal_id=goal.id, client_task_id=uuid4(), title="Private Task Title", **shared),
            Habit(
                client_habit_id=uuid4(),
                goal_id=goal.id,
                category="work",
                title="Private Habit Title",
                frequency_type="daily",
                time_zone="UTC",
                **shared,
            ),
            AgendaItem(
                client_agenda_item_id=uuid4(),
                goal_id=goal.id,
                title="Private Activity Title",
                category="personal",
                source_kind="personal_activity",
                scheduled_date=AS_OF.date(),
                time_zone="UTC",
                estimated_duration_minutes=17,
                **shared,
            ),
        ]
    )
    e.store.commit()
    assert (await training()) == before_training
    assert [result.row.to_dict() for result in await extract(e)] == before_acceptance


@pytest.mark.parametrize(
    "field,value,reason",
    [
        ("coverage_complete", None, AcceptanceExclusion.COVERAGE),
        ("coverage_complete", False, AcceptanceExclusion.COVERAGE),
        ("feature_snapshot", {}, AcceptanceExclusion.SNAPSHOT),
        ("feature_version", "incompatible", AcceptanceExclusion.VERSION),
        ("category_taxonomy_version", "incompatible", AcceptanceExclusion.VERSION),
        ("strategy_version", "rules-session-v1", AcceptanceExclusion.ACCUMULATED),
        ("strategy_version", "rules-general-v1", AcceptanceExclusion.ACCUMULATED),
        ("strategy_version", "unknown", AcceptanceExclusion.STRATEGY),
        ("divergence_detected", False, AcceptanceExclusion.STRATEGY),
        ("intention_id", None, AcceptanceExclusion.CONTEXT),
        ("observed_duration_seconds", 100, AcceptanceExclusion.SNAPSHOT),
    ],
)
async def test_invalid_evidence_is_excluded(fixture, field, value, reason):
    setattr(fixture.metric, field, value)
    (result,) = await extract(fixture)
    assert result.row is None and result.exclusion == reason


@pytest.mark.parametrize(
    "duration,persisted_duration,snapshot_duration,eligible",
    [
        (1200, 1200, 1200, True),
        (1200.000001, 1200, 1200, True),
        (1200.75, 1200, 1200, True),
        (1200.999999, 1200, 1200, True),
        (1201, 1200, 1200, False),
        (1199.999999, 1200, 1200, False),
        (1200.75, 1201, 1201, False),
        (1200.75, 1200, 1201, False),
        (1200.75, 1201, 1200, False),
        (0, 1200, 1200, False),
        (-0.25, 1200, 1200, False),
        (-1200, 1200, 1200, False),
    ],
)
async def test_window_duration_matches_producer_without_tolerance(
    fixture, duration, persisted_duration, snapshot_duration, eligible
):
    e = fixture
    e.metric.window_start = e.metric.window_end - timedelta(seconds=duration)
    e.metric.window_duration_seconds = persisted_duration
    snapshot = dict(e.metric.feature_snapshot)
    snapshot["window_duration_seconds"] = snapshot_duration
    snapshot["observed_window_ratio"] = snapshot["observed_duration_seconds"] / snapshot_duration
    # Inconsistent cases still have a structurally valid snapshot: they must
    # fail agreement with capture columns/times, not an unrelated feature check.
    assert isinstance(validate_feature_snapshot(snapshot), FeatureRecord)
    e.metric.feature_snapshot = snapshot
    (result,) = await extract(e)
    if eligible:
        assert result.row is not None
        assert result.row.features.window_duration_seconds == 1200
    else:
        assert result.row is None and result.exclusion == AcceptanceExclusion.SNAPSHOT


async def test_window_end_after_capture_remains_invalid(fixture):
    e = fixture
    e.metric.window_end += timedelta(microseconds=1)
    e.metric.window_start = e.metric.window_end - timedelta(seconds=1200.75)
    (result,) = await extract(e)
    assert result.row is None and result.exclusion == AcceptanceExclusion.SNAPSHOT


@pytest.mark.parametrize("kind", [ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING])
@pytest.mark.parametrize("policy", ["missing", "outdated", "late", "revoked", "reactivated"])
async def test_both_consents_capture_extraction_and_reactivation(fixture, kind, policy):
    e = fixture
    consent = next(item for item in e.consents if item.consent_type == kind)
    if policy == "missing":
        e.store.delete(consent)
    elif policy == "outdated":
        consent.notice_version = "old-version"
    elif policy == "late":
        consent.occurred_at = CAPTURED + timedelta(seconds=1)
    else:
        e.store.add(
            ConsentEvent(
                profile_id=e.profile.id,
                consent_type=kind,
                action=ConsentAction.REVOKED,
                notice_version=consent.notice_version,
                occurred_at=CAPTURED + timedelta(minutes=2),
            )
        )
        if policy == "reactivated":
            e.store.add(
                ConsentEvent(
                    profile_id=e.profile.id,
                    consent_type=kind,
                    action=ConsentAction.GRANTED,
                    notice_version=consent.notice_version,
                    occurred_at=CAPTURED + timedelta(minutes=3),
                )
            )
    (result,) = await extract(e)
    assert result.row is None
    if policy in ("revoked", "reactivated"):
        assert result.exclusion == AcceptanceExclusion.REVOKED


async def test_unknown_synthetic_and_payload_mismatch_origins(fixture):
    (result,) = await extract(
        fixture, registry=SourceRegistry(version="eunora-source-registry-v1", entries=())
    )
    assert result.exclusion == AcceptanceExclusion.ORIGIN
    (result,) = await extract(fixture, data_origin="verified_real")
    assert result.exclusion == AcceptanceExclusion.ORIGIN
    original = registry_for(fixture)
    fixture.metric.payload_fingerprint = "0" * 64
    (result,) = await extract(fixture, registry=original)
    assert result.exclusion == AcceptanceExclusion.ORIGIN


async def test_mismatched_human_history_and_accumulated_intervention(fixture):
    e = fixture
    e.response.action = InterventionStatus.INTENTIONAL_USE
    (result,) = await extract(e)
    assert result.exclusion == AcceptanceExclusion.RESPONSE
    e.intervention.strategy_version = "rules-session-v1"
    (result,) = await extract(e)
    assert result.exclusion == AcceptanceExclusion.ACCUMULATED


async def test_duplicate_payload_and_reactivation_only_allows_new_capture(fixture):
    e = fixture
    # A revocation before a subsequent valid grant does not forbid newly
    # captured metrics; it must still forbid metrics captured before withdrawal.
    for offset, action in ((-10, ConsentAction.REVOKED), (-5, ConsentAction.GRANTED)):
        e.store.add(
            ConsentEvent(
                profile_id=e.profile.id,
                consent_type=ConsentType.MODEL_TRAINING,
                action=action,
                notice_version=e.consents[1].notice_version,
                occurred_at=CAPTURED + timedelta(minutes=offset),
            )
        )
    (result,) = await extract(e)
    assert result.row is not None
    other = acceptance_entities()
    other.metric.profile_id = e.profile.id
    other.metric.intention_id = e.intention.id
    other.metric.id = uuid4()
    # Deliberately bypass normal API duplicate/overlap prevention in this fixture.
    e.store.add(other.metric)
    results = await extract(e)
    assert any(item.exclusion == AcceptanceExclusion.DUPLICATE for item in results)
