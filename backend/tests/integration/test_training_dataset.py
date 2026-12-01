"""BE-S19 real PostgreSQL checks; executed only by the integration CI job."""

from copy import deepcopy
from datetime import timedelta
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from pydantic import SecretStr
from sqlalchemy.exc import IntegrityError

from alembic import command
from app.core.config import settings
from app.domain.enums import ConsentAction, ConsentType, FeedbackRating, InterventionStatus
from app.ml.candidate import Pseudonymizer
from app.ml.dataset import FEATURE_NAMES, FEATURE_VERSION
from app.models import (
    AnonymousProfile,
    ConsentEvent,
    InterventionFeedback,
    InterventionPreference,
    InterventionResponseEvent,
    UsageMetric,
)
from app.services.training_dataset import iter_candidate_rows
from tests.dataset_support import AS_OF, CAPTURED, candidate_entities
from tests.integration.test_anonymous_flow import (
    authorization,
    create_intention,
    create_session,
    metric_payload,
    set_consent,
)
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)

pytestmark = pytest.mark.integration
PSEUDO = Pseudonymizer(SecretStr("synthetic-postgres-key-0123456789abcdef"))


@pytest.fixture
async def candidates(session_factory):
    created = []

    async def seed(db, *, profile=None):
        entities = candidate_entities(profile=profile)
        if profile is None:
            db.add(entities.profile)
            await db.flush()
            created.append(entities.profile.id)
            db.add_all(entities.consents)
        db.add(entities.metric)
        await db.flush()
        db.add(entities.intervention)
        await db.commit()
        return entities

    yield seed
    async with session_factory() as db:
        await db.execute(sa.delete(AnonymousProfile).where(AnonymousProfile.id.in_(created)))
        await db.commit()


async def own_results(db, owners, *, batch_size=1):
    keys = {PSEUDO.group_key(owner) for owner in owners}
    return [
        result.row
        async for result in iter_candidate_rows(db, PSEUDO, as_of=AS_OF, batch_size=batch_size)
        if result.row is not None and result.row.group_key in keys
    ]


async def test_postgres_relations_final_response_feedback_keyset_and_read_only(
    session_factory, candidates
):
    async with session_factory() as db:
        first = await candidates(db)
        second = await candidates(db, profile=first.profile)
        third = await candidates(db)
        second.intervention.status = InterventionStatus.INTENTIONAL_USE
        third.intervention.status = InterventionStatus.PENDING
        db.add(
            InterventionFeedback(
                profile_id=third.profile.id,
                intervention_id=third.intervention.id,
                rating=FeedbackRating.USEFUL,
                false_positive=False,
            )
        )
        for action in (InterventionStatus.POSTPONED, InterventionStatus.ACCEPTED):
            db.add(
                InterventionResponseEvent(
                    profile_id=first.profile.id,
                    intervention_id=first.intervention.id,
                    client_response_id=uuid4(),
                    action=action,
                    responded_at=CAPTURED + timedelta(minutes=1),
                )
            )
        await db.commit()
    async with session_factory() as db, db.begin():
        await db.execute(sa.text("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY"))
        rows = await own_results(db, [first.profile.id, third.profile.id])
        repeated = await own_results(db, [first.profile.id, third.profile.id], batch_size=2)
        assert [row.to_dict() for row in rows] == [row.to_dict() for row in repeated]
        assert len(rows) == 3
        assert sorted(row.sample.is_divergent for row in rows) == [0, 1, 1]
        assert len({row.group_key for row in rows}) == 2
        assert not db.new and not db.dirty and not db.deleted


@pytest.mark.parametrize("kind", [ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING])
@pytest.mark.parametrize("change", ["revoked", "outdated", "missing", "late", "capture_revoked"])
async def test_postgres_current_and_capture_consents(session_factory, candidates, kind, change):
    async with session_factory() as db:
        e = await candidates(db)
        event = next(c for c in e.consents if c.consent_type == kind)
        if change == "missing":
            await db.delete(event)
        elif change == "outdated":
            event.notice_version = "prior-version"
        elif change == "late":
            event.occurred_at = CAPTURED + timedelta(minutes=1)
        else:
            if change == "capture_revoked":
                event.action = ConsentAction.REVOKED
            db.add(
                ConsentEvent(
                    profile_id=e.profile.id,
                    consent_type=kind,
                    action=ConsentAction.REVOKED if change == "revoked" else ConsentAction.GRANTED,
                    notice_version=event.notice_version,
                    occurred_at=CAPTURED + timedelta(minutes=1),
                )
            )
        await db.commit()
        assert await own_results(db, [e.profile.id]) == []


async def test_postgres_deleted_and_cross_owner_records_are_excluded(session_factory, candidates):
    async with session_factory() as db:
        first = await candidates(db)
        second = await candidates(db)
        first.intervention.profile_id = second.profile.id
        await db.commit()
        assert await own_results(db, [first.profile.id]) == []
        first.intervention.profile_id = first.profile.id
        first.intervention.status = InterventionStatus.PENDING
        db.add(
            InterventionFeedback(
                profile_id=second.profile.id,
                intervention_id=first.intervention.id,
                rating=FeedbackRating.USEFUL,
                false_positive=False,
            )
        )
        await db.commit()
        assert await own_results(db, [first.profile.id]) == []
        await db.execute(
            sa.delete(AnonymousProfile).where(AnonymousProfile.id == second.profile.id)
        )
        await db.commit()
        assert await own_results(db, [second.profile.id]) == []


async def test_postgres_snapshot_persistence_legacy_and_timezone_change(
    client, session_factory, monkeypatch
):
    profile_id, token = await create_session(client)
    profile_id = UUID(profile_id)
    try:
        granted = await set_consent(client, token, "usage_metrics_processing", "granted")
        assert granted.status_code == 201
        intention = await create_intention(client, token)
        payload = metric_payload(intention_id=str(intention["id"]))
        payload["opening_count"] = None
        async with session_factory() as db:
            pref = await db.get(InterventionPreference, profile_id)
            pref.time_zone = "America/Santiago"
            await db.commit()
        response = await client.post(
            "/api/v1/usage-metrics", headers=authorization(token), json=payload
        )
        assert response.status_code == 201
        assert not any(name.startswith("feature_") for name in response.json()["metric"])
        metric_id = UUID(response.json()["metric"]["id"])
        async with session_factory() as db:
            metric = await db.get(UsageMetric, metric_id)
            original = deepcopy(metric.feature_snapshot)
            assert metric.feature_version == FEATURE_VERSION
            assert tuple(original) == FEATURE_NAMES
            assert original["opening_count_missing"] == 1
            pref = await db.get(InterventionPreference, profile_id)
            pref.time_zone = "Asia/Tokyo"
            await db.commit()
        async with session_factory() as db:
            metric = await db.get(UsageMetric, metric_id)
            assert metric.feature_snapshot == original
            # Old metrics remain accepted and do not acquire manufactured values.
            metric.feature_snapshot = metric.feature_version = None
            await db.commit()
            await db.refresh(metric)
            assert metric.feature_snapshot is None
            assert metric.feature_version is None
    finally:
        async with session_factory() as db:
            await db.execute(sa.delete(AnonymousProfile).where(AnonymousProfile.id == profile_id))
            await db.commit()


def test_new_migration_preserves_legacy_rows_checks_constraints_and_reverses(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261024_0006")
    e = candidate_entities()
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    metrics = sa.Table("usage_metrics", sa.MetaData(), autoload_with=database.engine)
    values = {column.name: getattr(e.metric, column.name) for column in metrics.columns}
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=e.profile.id, improvement_areas=[]))
        db.execute(metrics.insert().values(**values))
    command.upgrade(database.config, "head")
    inspector = sa.inspect(database.engine)
    assert "ck_metric_feature_snapshot_state" in {
        check["name"] for check in inspector.get_check_constraints("usage_metrics")
    }
    metrics = sa.Table("usage_metrics", sa.MetaData(), autoload_with=database.engine)
    with database.engine.connect() as db:
        stored = db.execute(sa.select(metrics)).mappings().one()
        assert all(
            stored[name] is None
            for name in ("feature_version", "feature_snapshot", "feature_exclusion_reason")
        )
        assert (
            db.scalar(sa.text("SELECT version_num FROM alembic_version"))
            == settings.expected_db_revision
        )
    invalid_states = [
        {"feature_version": FEATURE_VERSION},
        {"feature_snapshot": {}},
        {"feature_exclusion_reason": "invalid_context"},
        {"feature_version": FEATURE_VERSION, "feature_exclusion_reason": "uncontrolled"},
        {
            "feature_version": FEATURE_VERSION,
            "feature_snapshot": {},
            "feature_exclusion_reason": "invalid_context",
        },
    ]
    for state in invalid_states:
        with pytest.raises(IntegrityError), database.engine.begin() as db:
            db.execute(metrics.update().values(**state))
    with database.engine.begin() as db:
        db.execute(
            metrics.update().values(
                feature_version=FEATURE_VERSION, feature_snapshot=e.metric.feature_snapshot
            )
        )
    command.downgrade(database.config, "20261024_0006")
    assert not {"feature_snapshot", "feature_version", "feature_exclusion_reason"} & {
        col["name"] for col in sa.inspect(database.engine).get_columns("usage_metrics")
    }
    with database.engine.connect() as db:
        assert db.scalar(sa.select(sa.func.count()).select_from(metrics)) == 1
    command.upgrade(database.config, "head")
