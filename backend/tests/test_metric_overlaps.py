from datetime import timedelta
from unittest.mock import Mock
from uuid import uuid4

import pytest
from sqlalchemy import create_engine, select
from sqlalchemy.dialects import postgresql

from app.models import (
    AnonymousProfile,
    AnonymousSession,
    ConsentEvent,
    FocusSession,
    GuidingIntention,
    Intention,
    UsageMetric,
)
from tests.test_old_metrics import NOW, VERSION, metric_payload
from tests.test_old_metrics import metric_client as metric_client

OVERLAP_ERROR = {
    "error": {"code": "conflict", "message": "Usage metric window overlaps existing data"}
}


@pytest.fixture
def overlap_client(metric_client):
    h = metric_client
    engine = create_engine("sqlite://")
    # Execute the service's actual overlap SELECT against a small in-memory database.
    # PostgreSQL locking and concurrent transactions are tested separately in integration.
    with engine.begin() as connection:
        UsageMetric.__table__.create(connection)

        def seed_metric(start=NOW - timedelta(minutes=10), end=NOW, **changes):
            values = {
                "id": uuid4(),
                "client_metric_id": uuid4(),
                "profile_id": h.profile.id,
                "context_type": "none",
                "observed_category": "social",
                "category_taxonomy_version": VERSION,
                "window_start": start,
                "window_end": end,
                "window_duration_seconds": int((end - start).total_seconds()),
                "observed_duration_seconds": 300,
                "payload_fingerprint": "0" * 64,
                "strategy_name": "rules",
                "strategy_version": "rules-v1.1",
                "divergence_detected": False,
                "detection_score": 0.0,
                "detection_reason": "aligned_category",
                **changes,
            }
            connection.execute(UsageMetric.__table__.insert().values(**values))
            return values

        async def scalar(statement):
            expression = statement.column_descriptions[0]["expr"]
            if expression is ConsentEvent:
                return h.consent
            if expression is AnonymousProfile.id:
                return h.profile.id
            if expression is AnonymousSession.id:
                return h.session.id
            if expression is UsageMetric:
                return None
            if expression is Intention:
                return h.intention
            if expression is FocusSession:
                return h.focus
            if expression is GuidingIntention.id:
                return None
            if expression is UsageMetric.id:
                return connection.scalar(statement)
            return 0  # Intervention rate limit count.

        h.db.scalar.side_effect = scalar
        h.seed_metric = seed_metric
        h.connection = connection
        yield h
    engine.dispose()


def window_payload(start, end, **changes):
    return metric_payload(
        end,
        window_start=start.isoformat(),
        observed_duration_seconds=min(600, int((end - start).total_seconds())),
        **changes,
    )


@pytest.mark.parametrize(
    ("start_minutes", "end_minutes"),
    [(-10, 0), (-15, -5), (-5, 5), (-8, -2), (-15, 5)],
    ids=["exact", "overlaps_start", "overlaps_end", "contained", "contains"],
)
@pytest.mark.parametrize("old", [False, True])
async def test_overlaps_return_409_without_detection_or_writes(
    overlap_client, start_minutes, end_minutes, old
) -> None:
    h = overlap_client
    end = NOW - timedelta(seconds=1_801 if old else 0)
    existing = h.seed_metric(start=end - timedelta(minutes=10), end=end)
    before = h.connection.execute(select(UsageMetric.__table__)).one()
    payload = window_payload(
        end + timedelta(minutes=start_minutes),
        end + timedelta(minutes=end_minutes),
        intention_id=str(h.intention.id),
    )
    assert payload["client_metric_id"] != str(existing["client_metric_id"])

    response = await h.client.post("/api/v1/usage-metrics", json=payload)

    assert response.status_code == 409
    assert response.json() == OVERLAP_ERROR
    h.strategy.evaluate.assert_not_called()
    h.db.add.assert_not_called()
    h.db.flush.assert_not_awaited()
    h.db.commit.assert_not_awaited()
    h.db.get.assert_not_awaited()
    h.clock.now.assert_not_called()
    assert h.connection.execute(select(UsageMetric.__table__)).all() == [before]


@pytest.mark.parametrize(("start_minutes", "end_minutes"), [(-20, -10), (0, 5)])
async def test_adjacent_windows_are_allowed(overlap_client, start_minutes, end_minutes) -> None:
    h = overlap_client
    h.seed_metric()
    response = await h.client.post(
        "/api/v1/usage-metrics",
        json=window_payload(
            NOW + timedelta(minutes=start_minutes),
            NOW + timedelta(minutes=end_minutes),
            intention_id=str(h.intention.id),
        ),
    )

    assert response.status_code == 201
    assert response.json()["replayed"] is False
    h.strategy.evaluate.assert_called_once()
    h.db.commit.assert_awaited_once()


@pytest.mark.parametrize("separation", ["category", "profile", "taxonomy"])
async def test_same_window_in_another_logical_series_is_allowed(overlap_client, separation) -> None:
    h = overlap_client
    changes = {}
    if separation == "category":
        changes["observed_category"] = "work"
    elif separation == "profile":
        changes["profile_id"] = uuid4()
    else:
        changes["category_taxonomy_version"] = "categories-previous-v0"
    h.seed_metric(**changes)
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )

    assert response.status_code == 201
    assert response.json()["replayed"] is False
    assert response.json()["intervention"] is not None
    h.strategy.evaluate.assert_called_once()
    h.db.commit.assert_awaited_once()


async def test_changing_context_does_not_separate_the_series(overlap_client) -> None:
    h = overlap_client
    h.seed_metric(intention_id=h.intention.id, context_type="intention")
    h.focus = FocusSession(
        id=uuid4(),
        profile_id=h.profile.id,
        category="study",
        category_taxonomy_version=VERSION,
        started_at=NOW - timedelta(hours=2),
        planned_duration_seconds=10_800,
        outcome="active",
    )
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, focus_session_id=str(h.focus.id))
    )

    assert response.status_code == 409
    assert response.json() == OVERLAP_ERROR
    h.strategy.evaluate.assert_not_called()
    h.db.add.assert_not_called()


async def test_lock_and_overlap_queries_have_the_required_scope_and_order(overlap_client) -> None:
    h = overlap_client
    h.seed_metric()
    payload = metric_payload(NOW, intention_id=str(h.intention.id))
    assert (await h.client.post("/api/v1/usage-metrics", json=payload)).status_code == 409
    statements = [call.args[0] for call in h.db.scalar.await_args_list]

    assert len(statements) == 6
    lock = statements[0].compile(dialect=postgresql.dialect())
    assert str(lock).endswith("FOR UPDATE")
    assert lock.params == {"id_1": h.profile.id}
    session_lock = statements[1].compile(dialect=postgresql.dialect())
    assert str(session_lock).endswith("FOR UPDATE")
    assert "anonymous_sessions.revoked_at IS NULL" in str(session_lock)
    assert session_lock.params == {"id_1": h.session.id, "profile_id_1": h.profile.id}
    assert statements[2].column_descriptions[0]["entity"] is ConsentEvent
    assert statements[3].column_descriptions[0]["entity"] is UsageMetric
    assert statements[4].column_descriptions[0]["entity"] is Intention
    overlap = statements[5].compile(dialect=postgresql.dialect())
    sql = str(overlap)
    assert "usage_metrics.window_start < %(window_start_1)s" in sql
    assert "usage_metrics.window_end > %(window_end_1)s" in sql
    assert overlap.params == {
        "context_type_1": "general_usage_v1",
        "profile_id_1": h.profile.id,
        "observed_category_1": "social",
        "category_taxonomy_version_1": VERSION,
        "window_start_1": NOW,
        "window_end_1": NOW - timedelta(minutes=10),
        "param_1": 1,
    }
    assert "client_metric_id" not in sql
    assert "intention_id" not in sql
    assert "focus_session_id" not in sql


@pytest.mark.parametrize("changed_content", [False, True])
async def test_replay_and_id_conflict_follow_lock_and_consent_but_precede_overlap(
    metric_client, changed_content
) -> None:
    h = metric_client
    payload = metric_payload(NOW, intention_id=str(h.intention.id))
    created = await h.client.post("/api/v1/usage-metrics", json=payload)
    assert created.status_code == 201
    metric, intervention = [call.args[0] for call in h.db.add.call_args_list]
    h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, metric, intervention]
    h.db.reset_mock()
    h.strategy.reset_mock()
    h.clock.reset_mock()
    if changed_content:
        payload["observed_duration_seconds"] = 500
    response = await h.client.post("/api/v1/usage-metrics", json=payload)

    assert response.status_code == (409 if changed_content else 200)
    if changed_content:
        assert response.json() == {
            "error": {
                "code": "conflict",
                "message": "client_metric_id was already used with different content",
            }
        }
    else:
        assert response.json() == {**created.json(), "replayed": True}
    assert h.db.scalar.await_count == (4 if changed_content else 5)
    h.strategy.evaluate.assert_not_called()
    h.clock.now.assert_not_called()
    h.db.add.assert_not_called()
    h.db.commit.assert_not_awaited()
    h.db.get.assert_not_awaited()


@pytest.mark.parametrize("context_field", ["intention_id", "focus_session_id"])
@pytest.mark.parametrize("foreign", [False, True])
async def test_missing_or_foreign_context_returns_404_before_overlap(
    metric_client, context_field, foreign
) -> None:
    h = metric_client
    context_id = h.intention.id if foreign else uuid4()
    h.db.scalar.side_effect = [h.profile.id, h.session.id, h.consent, None, None]
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, **{context_field: str(context_id)})
    )

    assert response.status_code == 404
    assert h.db.scalar.await_count == 5
    context_query = h.db.scalar.await_args.args[0]
    assert context_query.compile().params == {"id_1": context_id, "profile_id_1": h.profile.id}
    h.strategy.evaluate.assert_not_called()
    h.clock.now.assert_not_called()
    h.db.add.assert_not_called()


@pytest.mark.parametrize(
    "profile_exists", [False, True], ids=["deleted-profile", "revoked-session"]
)
async def test_inactive_session_returns_401_before_consent_or_overlap(
    metric_client, profile_exists
) -> None:
    h = metric_client
    h.db.scalar.side_effect = [h.profile.id, None] if profile_exists else [None]
    response = await h.client.post("/api/v1/usage-metrics", json=metric_payload(NOW))

    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    assert response.json()["error"]["code"] == "unauthorized"
    assert h.db.scalar.await_count == (2 if profile_exists else 1)
    h.strategy.evaluate.assert_not_called()
    h.db.add.assert_not_called()


async def test_missing_consent_returns_403_after_lock_before_overlap(metric_client) -> None:
    h = metric_client
    h.db.scalar.side_effect = [h.profile.id, h.session.id, None]
    response = await h.client.post("/api/v1/usage-metrics", json=metric_payload(NOW))

    assert response.status_code == 403
    assert h.db.scalar.await_count == 3
    lock = h.db.scalar.await_args_list[0].args[0].compile(dialect=postgresql.dialect())
    assert str(lock).endswith("FOR UPDATE")
    assert lock.params == {"id_1": h.profile.id}
    h.strategy.evaluate.assert_not_called()
    h.clock.now.assert_not_called()
    h.db.add.assert_not_called()


async def test_detector_runs_only_after_lock_context_and_overlap_checks(overlap_client) -> None:
    h = overlap_client
    real_evaluate = h.strategy.evaluate._mock_wraps

    def evaluate(features):
        assert h.db.scalar.await_count == 7
        assert h.clock.now.call_count == 1
        return real_evaluate(features)

    h.strategy.evaluate = Mock(side_effect=evaluate)
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )

    assert response.status_code == 201
    assert response.json()["intervention"] is not None
    h.strategy.evaluate.assert_called_once()
