"""BE-7 against the migrated disposable PostgreSQL database."""

import asyncio
import json
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
from sqlalchemy import event, func, select, update
from sqlalchemy.exc import IntegrityError

from app.api.routes import usage
from app.core.config import settings
from app.domain.enums import ConsentAction, ConsentType
from app.ml.acceptance import SourceEntry, SourceRegistry
from app.ml.accumulated import DecisionEvidence
from app.ml.shadow_artifact import ShadowRelease
from app.models import (
    AcceptanceShadow,
    ConsentEvent,
    Intervention,
    InterventionPreference,
    UsageMetric,
)
from app.services.acceptance_dataset import AcceptanceExclusion, iter_accumulated_acceptance_rows
from app.services.consents import acceptance_notice_versions
from app.services.retention import purge_expired
from app.services.shadow_prediction import persist_prediction
from tests.acceptance_support import PSEUDO
from tests.integration.test_general_usage import contend
from tests.integration.test_general_usage_rules import general as general
from tests.integration.test_general_usage_rules import rules as rules
from tests.integration.test_old_metrics import anonymous_session, authorization
from tests.integration.test_session_offtask import clock as clock
from tests.integration.test_session_offtask import session as session
from tests.test_general_usage import payload as general_payload

pytestmark = pytest.mark.integration


async def training_grant(factory, owner, at):
    async with factory() as db, db.begin():
        db.add(
            ConsentEvent(
                profile_id=owner,
                consent_type=ConsentType.MODEL_TRAINING,
                action=ConsentAction.GRANTED,
                notice_version=settings.model_training_notice_version,
                occurred_at=at,
            )
        )


async def read(factory, key):
    async with factory() as db:
        return await db.get(AcceptanceShadow, key)


def scorer(reviewed_at, probability=0.71):
    return SimpleNamespace(
        version="a" * 64,
        release=ShadowRelease(
            version="eunora-acceptance-shadow-release-v1",
            candidate_manifest_sha256="a" * 64,
            consent_notice_versions=acceptance_notice_versions(accumulated_features=True),
            reviewed_at=reviewed_at,
            expires_at=datetime.now(UTC) + timedelta(minutes=5),
            shadow_authorized=True,
        ),
        probability=Mock(return_value=probability),
    )


async def prepare_general_scoring(rules, factory, monkeypatch):
    monkeypatch.setattr(settings, "ml_shadow_enabled", True)
    monkeypatch.setattr(settings, "metric_intervention_max_age_seconds", 3600)
    reviewed_at = datetime.now(UTC)
    # Keep the old capture windows and a recently issued release in the same civil day.
    # The fixed offset is selected from the test clock to avoid a midnight boundary.
    zone = "UTC" if 2 <= reviewed_at.hour <= 22 else "Etc/GMT-8"
    async with factory() as db, db.begin():
        preferences = await db.get(InterventionPreference, rules.owner_id)
        preferences.time_zone = zone
    await training_grant(factory, rules.owner_id, rules.begin - timedelta(minutes=2))
    rules.clock.now.side_effect = lambda _tz: datetime.now(UTC)
    return scorer(reviewed_at)


@pytest.mark.parametrize("enabled,authorized", [(False, True), (True, False), (True, True)])
async def test_focus_captures_only_windows_used_by_rule(
    session, clock, client, session_factory, monkeypatch, enabled, authorized
):
    monkeypatch.setattr(settings, "ml_shadow_enabled", enabled)
    owner, token, base, payload, post = session
    if authorized:
        await training_grant(session_factory, owner, base - timedelta(minutes=1))
    else:
        # Consent at decision time alone cannot authorize the first window.
        await training_grant(session_factory, owner, base + timedelta(minutes=1))
    first = payload(0, 5, "social", 120)
    focus_id = first["focus_session_id"]
    clock.now.return_value = base + timedelta(minutes=5)
    assert (await post(first)).json()["intervention"] is None

    async def phase(action, minute):
        clock.now.return_value = base + timedelta(minutes=minute)
        response = await client.post(
            f"/api/v1/focus-sessions/{focus_id}/events",
            headers=authorization(token),
            json={"client_event_id": str(uuid4()), "action": action},
        )
        assert response.status_code == 201, response.text

    await phase("pause", 5)
    clock.now.return_value = base + timedelta(minutes=10)
    assert (await post(payload(5, 10, "entertainment", 300))).json()["intervention"] is None
    await phase("resume", 10)
    clock.now.return_value = base + timedelta(minutes=15)
    incomplete = {**payload(10, 15, "entertainment", 90), "coverage_complete": False}
    assert (await post(incomplete)).json()["intervention"] is None
    assert (await post(payload(10, 15, "video", 90))).json()["intervention"] is None
    await phase("start_rest", 15)
    clock.now.return_value = base + timedelta(minutes=20)
    assert (await post(payload(15, 20, "other", 300))).json()["intervention"] is None
    await phase("end_rest", 20)
    clock.now.return_value = base + timedelta(minutes=25)

    trigger = {**payload(20, 25, "communication", 90), "opening_count": None}
    first_result, retry = sorted(
        await asyncio.gather(post(trigger), post(trigger)), key=lambda result: -result.status_code
    )
    assert [first_result.status_code, retry.status_code] == [201, 200]
    intervention = first_result.json()["intervention"]
    assert intervention == retry.json()["intervention"]
    assert intervention["reason_code"] == "category_divergence"
    assert intervention["score"] == 1.0
    key = UUID(intervention["id"])
    row = await read(session_factory, key)
    if not enabled or not authorized:
        assert row is None
        return
    assert row.probability is None
    assert row.profile_id == owner
    evidence = DecisionEvidence.model_validate_json(json.dumps(row.evidence))
    features = evidence.predictors()
    assert features["observed_seconds"] == features["off_task_seconds"] == 300
    assert features["window_count"] == features["windows_with_openings_evidence"] + 1 == 3
    assert features["covered_seconds"] == features["work_seconds"] == 900
    assert features["horizon_seconds"] == features["evidence_span_seconds"] == 1500
    assert features["previous_interventions_24h"] == 0
    assert {item.category: item.observed_seconds for item in evidence.windows} == {
        "social": 120,
        "video": 90,
        "communication": 90,
    }
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(AcceptanceShadow)
                .where(AcceptanceShadow.profile_id == owner)
            )
            == 1
        )


async def test_focus_conflicting_requests_commit_one_metric_and_one_snapshot(
    session, clock, session_factory, integration_engine, monkeypatch
):
    monkeypatch.setattr(settings, "ml_shadow_enabled", True)
    owner, _, base, payload, post = session
    await training_grant(session_factory, owner, base - timedelta(minutes=1))
    clock.now.return_value = base + timedelta(minutes=5)
    bodies = [payload(0, 5, "social", 300), payload(0, 5, "video", 300)]
    results = await contend(
        SimpleNamespace(owner_id=owner),
        session_factory,
        integration_engine,
        [lambda: post(bodies[0]), lambda: post(bodies[1])],
    )
    assert sorted(r.status_code for r in results) == [201, 409]
    winner = next(r.json() for r in results if r.status_code == 201)
    key = UUID(winner["intervention"]["id"])
    original = await read(session_factory, key)
    assert original is not None
    assert len(original.evidence["windows"]) == 1
    assert original.evidence["windows"][0]["category"] == winner["metric"]["observed_category"]

    late = await post({**payload(0, 5, "unknown", 1), "coverage_complete": False})
    assert late.status_code == 409
    body = next(
        item for item in bodies if item["client_metric_id"] == winner["metric"]["client_metric_id"]
    )
    replay = await post(body)
    assert replay.status_code == 200
    assert replay.json() == {**winner, "replayed": True}

    async with session_factory() as db:
        stored = (
            await db.scalars(select(UsageMetric).where(UsageMetric.profile_id == owner))
        ).one()
        intervention = (
            await db.scalars(select(Intervention).where(Intervention.profile_id == owner))
        ).one()
        shadow = (
            await db.scalars(select(AcceptanceShadow).where(AcceptanceShadow.profile_id == owner))
        ).one()
        assert stored.client_metric_id == UUID(body["client_metric_id"])
        assert stored.observed_duration_seconds == 300
        assert intervention.id == shadow.intervention_id == key
        assert intervention.usage_metric_id == stored.id
        assert shadow.evidence == original.evidence


@pytest.mark.parametrize("corrupt", [False, True])
async def test_historical_focus_partition_is_checked_by_inference_and_export(
    session, clock, session_factory, client, monkeypatch, corrupt
):
    monkeypatch.setattr(settings, "ml_shadow_enabled", True)
    monkeypatch.setattr(settings, "metric_intervention_max_age_seconds", 10800)
    owner, token, base, payload, post = session
    await training_grant(session_factory, owner, base - timedelta(minutes=1))
    model = scorer(datetime.now(UTC))
    clock.now.return_value = datetime.now(UTC)
    body = payload(0, 5, "social", 300)
    response = await post(body)
    assert response.status_code == 201, response.text
    original = response.json()
    metric_id = UUID(original["metric"]["id"])
    key = UUID(original["intervention"]["id"])
    shadow = await read(session_factory, key)
    assert shadow is not None

    async with session_factory() as db, db.begin():
        trigger = await db.get(UsageMetric, metric_id)
        source = SourceEntry(
            metric_id=metric_id,
            payload_fingerprint=trigger.payload_fingerprint,
            origin="synthetic",
            review_reference="test",
        )
        if corrupt:
            # Emulate an incomplete category admitted after this historical decision.
            old_row = {
                column.key: getattr(trigger, column.key) for column in UsageMetric.__table__.columns
            }
            old_row.update(
                id=uuid4(),
                client_metric_id=uuid4(),
                observed_category="unknown",
                observed_duration_seconds=1,
                coverage_complete=False,
                divergence_detected=False,
            )
            db.add(UsageMetric(**old_row))

    await persist_prediction(session_factory, owner, key, model)
    after = await read(session_factory, key)
    assert after.evidence == shadow.evidence
    if corrupt:
        model.probability.assert_not_called()
        assert after.probability is None
    else:
        model.probability.assert_called_once()
        assert after.probability == 0.71

    replay = await post(body)
    assert replay.status_code == 200 and replay.json() == {**original, "replayed": True}
    accepted = await client.post(
        f"/api/v1/interventions/{key}/responses",
        headers=authorization(token),
        json={"client_response_id": str(uuid4()), "action": "accepted"},
    )
    assert accepted.status_code == 200, accepted.text
    async with session_factory() as db:
        rows = [
            result.row
            async for result in iter_accumulated_acceptance_rows(
                db,
                PSEUDO,
                as_of=datetime.now(UTC),
                registry=SourceRegistry(version="eunora-source-registry-v1", entries=(source,)),
                data_origin="synthetic",
            )
            if result.row is not None
        ]
    if corrupt:
        assert rows == []
    else:
        assert len(rows) == 1
        assert rows[0].intervention_accepted == 1
        assert rows[0].features == model.probability.call_args.args[0]


@pytest.mark.parametrize(
    "change", ["training_revoked", "usage_revoked", "downgrade", "delete", "expire"]
)
async def test_general_predicts_once_and_links_response_before_privacy_cleanup(
    rules, client, session_factory, monkeypatch, change
):
    model = await prepare_general_scoring(rules, session_factory, monkeypatch)

    async def predict(owner, intervention_id):
        await asyncio.gather(
            persist_prediction(session_factory, owner, intervention_id, model),
            persist_prediction(session_factory, owner, intervention_id, model),
        )

    monkeypatch.setattr(usage, "predict_after_response", predict)
    first = await rules.post(
        rules.payload(observed_category="video", observed_duration_seconds=120)
    )
    assert first.status_code == 201 and first.json()["intervention"] is None
    body = general_payload(
        window_start=(rules.begin + timedelta(minutes=5)).isoformat(),
        window_end=(rules.begin + timedelta(minutes=10)).isoformat(),
        observed_category="social",
        observed_duration_seconds=180,
    )
    created = await rules.post(body)
    assert created.status_code == 201, created.text
    key = UUID(created.json()["intervention"]["id"])
    replay = await rules.post(body)
    assert (
        replay.status_code == 200
        and replay.json()["intervention"] == created.json()["intervention"]
    )
    row = await read(session_factory, key)
    assert row.probability == 0.71
    assert row.model_version == "a" * 64
    expected = model.probability.call_args.args[0]
    assert expected["intention"] == "social_media"
    assert expected["observed_seconds"] == 300
    assert expected["seconds_social"] == 180 and expected["seconds_video"] == 120
    assert expected["covered_seconds"] == 600
    model.probability.reset_mock()

    response = await client.post(
        f"/api/v1/interventions/{key}/responses",
        headers=rules.headers,
        json={"client_response_id": str(uuid4()), "action": "accepted"},
    )
    assert response.status_code == 200, response.text
    async with session_factory() as db:
        intervention = await db.get(Intervention, key)
        assert intervention.responded_at > row.predicted_at
        metrics = (
            await db.scalars(select(UsageMetric).where(UsageMetric.profile_id == rules.owner_id))
        ).all()
        sources = tuple(
            SourceEntry(
                metric_id=metric.id,
                payload_fingerprint=metric.payload_fingerprint,
                origin="synthetic",
                review_reference="test",
            )
            for metric in metrics
        )
        for registered in (sources[:1], sources):
            rows = [
                result
                async for result in iter_accumulated_acceptance_rows(
                    db,
                    PSEUDO,
                    as_of=datetime.now(UTC),
                    registry=SourceRegistry(
                        version="eunora-source-registry-v1", entries=registered
                    ),
                    data_origin="synthetic",
                )
            ]
            if registered == sources:
                sample = next(result.row for result in rows if result.row is not None)
                assert sample.intervention_accepted == 1
                assert sample.features == expected
            else:
                assert any(result.exclusion == AcceptanceExclusion.ORIGIN for result in rows)

    export = await client.get("/api/v1/profiles/me/export", headers=rules.headers)
    assert export.status_code == 200
    assert export.json()["data"]["acceptance_shadow"][0]["intervention_id"] == str(key)

    if change == "delete":
        response = await client.delete("/api/v1/profiles/me", headers=rules.headers)
        assert response.status_code == 200, response.text
    elif change == "expire":
        # The first contributing window expires before the triggering metric.
        async with session_factory() as db:
            await purge_expired(db, now=rules.begin + timedelta(days=90, minutes=6))
            assert await db.get(Intervention, key) is not None
    else:
        training = change == "training_revoked"
        response = await client.post(
            "/api/v1/privacy/consent-events",
            headers=rules.headers,
            json={
                "consent_type": "model_training" if training else "usage_metrics_processing",
                "notice_version": (
                    settings.model_training_notice_version
                    if training
                    else settings.usage_metrics_notice_version
                ),
                "action": "granted" if change == "downgrade" else "revoked",
            },
        )
        assert response.status_code == 201, response.text
    assert await read(session_factory, key) is None
    await persist_prediction(session_factory, rules.owner_id, key, model)
    model.probability.assert_not_called()


async def test_database_savepoint_failure_preserves_rule_intervention(
    session, clock, session_factory, monkeypatch
):
    monkeypatch.setattr(settings, "ml_shadow_enabled", True)
    owner, _, base, payload, post = session
    await training_grant(session_factory, owner, base - timedelta(minutes=1))
    clock.now.return_value = base + timedelta(minutes=5)
    body = payload(0, 5, "social", 300)

    def invalidate_insert(_mapper, _connection, shadow):
        shadow.evidence_version = "x" * 100

    event.listen(AcceptanceShadow, "before_insert", invalidate_insert)
    try:
        response = await post(body)
    finally:
        event.remove(AcceptanceShadow, "before_insert", invalidate_insert)
    assert response.status_code == 201, response.text
    key = UUID(response.json()["intervention"]["id"])
    assert await read(session_factory, key) is None
    replay = await post(body)
    assert replay.status_code == 200 and replay.json()["intervention"]["id"] == str(key)


async def test_inference_failure_and_mismatched_owner_cannot_modify_prediction(
    rules, client, session_factory, monkeypatch
):
    model = await prepare_general_scoring(rules, session_factory, monkeypatch)
    model.probability.side_effect = RuntimeError("private contents")
    response = await rules.post(rules.payload(observed_duration_seconds=300))
    assert response.status_code == 201, response.text
    key = UUID(response.json()["intervention"]["id"])
    await persist_prediction(session_factory, rules.owner_id, key, model)
    model.probability.assert_called_once()
    assert (await read(session_factory, key)).probability is None

    other, other_token = await anonymous_session(client)
    async with session_factory() as db, db.begin():
        with pytest.raises(IntegrityError):
            # A valid profile cannot claim a different owner's intervention.
            async with db.begin_nested():
                await db.execute(
                    update(AcceptanceShadow)
                    .where(AcceptanceShadow.intervention_id == key)
                    .values(profile_id=other)
                )
    model.probability.reset_mock(side_effect=True)
    revoked = await client.post(
        "/api/v1/privacy/consent-events",
        headers=authorization(other_token),
        json={
            "consent_type": "model_training",
            "notice_version": settings.model_training_notice_version,
            "action": "revoked",
        },
    )
    assert revoked.status_code == 201
    await persist_prediction(session_factory, rules.owner_id, key, model)
    model.probability.assert_not_called()
