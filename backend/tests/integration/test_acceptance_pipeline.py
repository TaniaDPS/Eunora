"""PostgreSQL 16 disposable schema only. No Alembic upgrades or external DBs."""

from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import httpx
import pytest
from sqlalchemy import delete, text
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.schema import CreateSchema, DropSchema

from app.db.base import Base
from app.db.session import get_db
from app.domain.enums import ConsentAction, ConsentType, FeedbackRating, InterventionStatus
from app.main import app
from app.ml.acceptance import SourceEntry, SourceRegistry
from app.models import AnonymousProfile, ConsentEvent, InterventionFeedback, UsageMetric
from app.services.acceptance_dataset import AcceptanceExclusion, iter_acceptance_rows
from tests.acceptance_support import PSEUDO, acceptance_entities, registry_for
from tests.dataset_support import AS_OF, CAPTURED
from tests.integration.conftest import _integration_url
from tests.integration.test_anonymous_flow import (
    authorization,
    create_intention,
    create_session,
    metric_payload,
    set_consent,
)

pytestmark = pytest.mark.integration


@pytest.fixture(scope="module")
async def acceptance_engine():
    # An independent schema avoids sharing tables with existing migration tests,
    # regardless of collection order. The guard requires a local tmpfs container.
    schema = f"be6_acceptance_{uuid4().hex}"
    engine = create_async_engine(
        _integration_url(), connect_args={"options": f"-csearch_path={schema}"}
    )
    try:
        async with engine.begin() as connection:
            version = await connection.scalar(text("SHOW server_version_num"))
            assert 160000 <= int(version) < 170000
            await connection.execute(CreateSchema(schema))
            await connection.run_sync(Base.metadata.create_all)
        yield engine
    finally:
        async with engine.begin() as connection:
            await connection.execute(DropSchema(schema, cascade=True, if_exists=True))
        await engine.dispose()


@pytest.fixture
async def evidence(acceptance_engine):
    factory = async_sessionmaker(acceptance_engine, expire_on_commit=False)
    async with factory() as db:
        e = acceptance_entities()
        db.add_all([e.profile, *e.consents, e.intention, e.metric, e.intervention, e.response])
        await db.commit()
        owner_id = e.profile.id
        yield e, db
        await db.rollback()
        await db.execute(delete(AnonymousProfile).where(AnonymousProfile.id == owner_id))
        await db.commit()


async def extract(e, db, **changes):
    return [
        result
        async for result in iter_acceptance_rows(
            db,
            PSEUDO,
            as_of=AS_OF,
            registry=changes.pop("registry", registry_for(e)),
            data_origin="synthetic",
            batch_size=1,
            **changes,
        )
    ]


@pytest.mark.parametrize(
    "action,label",
    [
        (InterventionStatus.ACCEPTED, 1),
        (InterventionStatus.REJECTED, 0),
        (InterventionStatus.INTENTIONAL_USE, 0),
    ],
)
async def test_postgres_read_only_relations_and_separate_feedback(evidence, action, label):
    e, db = evidence
    e.intervention.status = e.response.action = action
    db.add(
        InterventionFeedback(
            profile_id=e.profile.id,
            intervention_id=e.intervention.id,
            rating=FeedbackRating.INCORRECT,
            false_positive=True,
        )
    )
    await db.commit()
    await db.execute(text("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY"))
    (result,) = await extract(e, db)
    assert result.row.intervention_accepted == label
    assert result.subject_digest is not None
    assert await db.scalar(text("SHOW transaction_read_only")) == "on"
    assert await db.scalar(text("SELECT to_regclass('alembic_version')")) is None


@pytest.mark.parametrize("kind", [ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING])
async def test_postgres_revoked_then_granted_remains_excluded(evidence, kind):
    e, db = evidence
    original = next(item for item in e.consents if item.consent_type == kind)
    for offset, action in ((2, ConsentAction.REVOKED), (3, ConsentAction.GRANTED)):
        db.add(
            ConsentEvent(
                profile_id=e.profile.id,
                consent_type=kind,
                action=action,
                notice_version=original.notice_version,
                occurred_at=CAPTURED + timedelta(minutes=offset),
            )
        )
    await db.commit()
    (result,) = await extract(e, db)
    assert result.row is None and result.exclusion == AcceptanceExclusion.REVOKED


@pytest.mark.parametrize("kind", [ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING])
@pytest.mark.parametrize("state", ["missing", "outdated", "late"])
async def test_postgres_consent_must_be_current_at_both_times(evidence, kind, state):
    e, db = evidence
    consent = next(item for item in e.consents if item.consent_type == kind)
    if state == "missing":
        await db.delete(consent)
    elif state == "outdated":
        consent.notice_version = "old-version"
    else:
        consent.occurred_at = CAPTURED + timedelta(minutes=1)
    await db.commit()
    (result,) = await extract(e, db)
    assert result.row is None


async def test_postgres_mismatched_owner_response_and_deleted_owner(evidence):
    e, db = evidence
    other = AnonymousProfile()
    db.add(other)
    await db.flush()
    e.response.profile_id = other.id
    await db.commit()
    (result,) = await extract(e, db)
    assert result.exclusion == AcceptanceExclusion.RESPONSE
    e.response.profile_id = e.profile.id
    e.intervention.profile_id = other.id
    await db.commit()
    (result,) = await extract(e, db)
    assert result.exclusion == AcceptanceExclusion.INTERVENTION
    await db.delete(other)
    await db.delete(e.profile)
    await db.commit()
    assert await extract(e, db) == []


@pytest.mark.parametrize(
    "change,reason",
    [
        ("coverage", AcceptanceExclusion.COVERAGE),
        ("accumulated", AcceptanceExclusion.ACCUMULATED),
        ("pending", AcceptanceExclusion.RESPONSE),
        ("unknown_origin", AcceptanceExclusion.ORIGIN),
        ("version", AcceptanceExclusion.VERSION),
        ("snapshot", AcceptanceExclusion.SNAPSHOT),
    ],
)
async def test_postgres_eligibility_failures(evidence, change, reason):
    e, db = evidence
    options = {}
    if change == "coverage":
        e.metric.coverage_complete = None
    elif change == "accumulated":
        e.metric.strategy_version = "rules-session-v1"
    elif change == "pending":
        await db.delete(e.response)
        e.intervention.status = InterventionStatus.PENDING
        e.intervention.responded_at = None
    elif change == "version":
        e.metric.feature_version = "incompatible"
    elif change == "snapshot":
        e.metric.feature_snapshot = {}
    else:
        options["registry"] = SourceRegistry(version="eunora-source-registry-v1", entries=())
    await db.commit()
    (result,) = await extract(e, db, **options)
    assert result.row is None and result.exclusion == reason


@pytest.mark.parametrize("microseconds", [0, 750000])
async def test_api_persistence_and_extraction_share_duration_semantics(
    acceptance_engine, monkeypatch, microseconds
):
    factory = async_sessionmaker(acceptance_engine, expire_on_commit=False)

    async def override_get_db():
        async with factory() as db:
            yield db

    # Use the existing API and production services against our disposable schema;
    # no manually constructed metric/snapshot/intervention/response records.
    monkeypatch.setitem(app.dependency_overrides, get_db, override_get_db)
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        owner_id, token = await create_session(client)
        try:
            for kind in ("usage_metrics_processing", "model_training"):
                assert (await set_consent(client, token, kind, "granted")).status_code == 201
            intention = await create_intention(client, token)
            end = datetime.now(UTC) - timedelta(seconds=2)
            duration = timedelta(seconds=1200, microseconds=microseconds)
            payload = metric_payload(intention_id=str(intention["id"]))
            payload.update(
                window_start=(end - duration).isoformat(),
                window_end=end.isoformat(),
                coverage_complete=True,
            )
            response = await client.post(
                "/api/v1/usage-metrics", headers=authorization(token), json=payload
            )
            assert response.status_code == 201
            body = response.json()
            assert body["intervention"] is not None
            answered = await client.post(
                f"/api/v1/interventions/{body['intervention']['id']}/responses",
                headers=authorization(token),
                json={"client_response_id": str(uuid4()), "action": "accepted"},
            )
            assert answered.status_code == 200
            # A fresh DB session verifies actual PostgreSQL persistence rather
            # than retaining the producer's in-memory snapshot.
            async with factory() as db:
                metric = await db.get(UsageMetric, UUID(body["metric"]["id"]))
                assert (metric.window_end - metric.window_start) == duration
                assert metric.window_duration_seconds == 1200
                assert metric.feature_snapshot["window_duration_seconds"] == 1200
                registry = SourceRegistry(
                    version="eunora-source-registry-v1",
                    entries=(
                        SourceEntry(
                            metric_id=metric.id,
                            payload_fingerprint=metric.payload_fingerprint,
                            origin="synthetic",
                            review_reference="synthetic-api-persistence",
                        ),
                    ),
                )
                results = [
                    item
                    async for item in iter_acceptance_rows(
                        db,
                        PSEUDO,
                        as_of=datetime.now(UTC),
                        registry=registry,
                        data_origin="synthetic",
                    )
                ]
                (result,) = results
                assert result.row is not None
                assert result.row.intervention_accepted == 1
                assert result.row.features.window_duration_seconds == metric.window_duration_seconds
            # The API still rejects equal/reversed bounds before persistence.
            for invalid_start in (end, end + timedelta(microseconds=1)):
                invalid = {
                    **payload,
                    "client_metric_id": str(uuid4()),
                    "window_start": invalid_start.isoformat(),
                }
                rejected = await client.post(
                    "/api/v1/usage-metrics", headers=authorization(token), json=invalid
                )
                assert rejected.status_code == 422
        finally:
            async with factory() as db:
                await db.execute(
                    delete(AnonymousProfile).where(AnonymousProfile.id == UUID(owner_id))
                )
                await db.commit()
