import asyncio
from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy import func, select, text

from alembic import command
from app.core.config import settings
from app.domain.enums import ConsentAction, ConsentType
from app.models import AnonymousProfile, ConsentEvent, WellbeingCheckIn
from app.services.wellbeing import purge_expired
from tests.integration.test_agenda import snapshot
from tests.integration.test_intervention_responses import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)

pytestmark = pytest.mark.integration
PATH = "/api/v1/wellbeing-check-ins"


def payload(grant=None, **changes):
    return {
        "recorded_at": datetime.now(UTC).isoformat(),
        "consent_event_at": grant["occurred_at"] if grant else datetime.now(UTC).isoformat(),
        "consent_notice_version": (
            grant["notice_version"] if grant else settings.wellbeing_notice_version
        ),
        "time_zone": "America/Santiago",
        "mood": 4,
        "energy": 2,
        **changes,
    }


async def consent(client, headers, action="granted", version=None):
    return await client.post(
        "/api/v1/privacy/consent-events",
        headers=headers,
        json={
            "consent_type": "wellbeing_history",
            "action": action,
            "notice_version": version or settings.wellbeing_notice_version,
            **(
                {"presented_notice_version": version or settings.wellbeing_notice_version}
                if action == "granted"
                else {}
            ),
        },
    )


async def owner(client):
    profile, token = await create_session(client)
    return profile, authorization(token)


async def test_independent_consent_versions_revoke_and_regrant(client, monkeypatch):
    _, headers = await owner(client)
    path = f"{PATH}/{uuid4()}"
    data = payload()
    assert (await client.put(path, headers=headers, json=data)).status_code == 403
    assert (await consent(client, headers, version="old")).status_code == 409
    first = await consent(client, headers)
    assert first.status_code == 201
    # A later grant cannot authorize a past capture, even with matching proof.
    assert (
        await client.put(
            path,
            headers=headers,
            json={**data, "consent_event_at": first.json()["occurred_at"]},
        )
    ).status_code == 403
    data = payload(first.json())
    assert (await client.put(path, headers=headers, json=data)).status_code == 201
    assert (await consent(client, headers, "revoked")).status_code == 201
    assert (await client.put(path, headers=headers, json=data)).status_code == 403
    # Revocation stops writes, not access/export/deletion of existing own history.
    assert (await client.get(path, headers=headers)).status_code == 200
    assert (await client.get(PATH + "/export", headers=headers)).json()["check_ins"][0]["mood"] == 4
    second = await consent(client, headers)
    assert second.status_code == 201
    assert (await client.put(f"{PATH}/{uuid4()}", headers=headers, json=data)).status_code == 403
    assert (
        await client.put(f"{PATH}/{uuid4()}", headers=headers, json=payload(second.json()))
    ).status_code == 201
    monkeypatch.setattr(settings, "wellbeing_notice_version", "wellbeing-v3")
    assert (await consent(client, headers, version="wellbeing-v2")).status_code == 409
    assert (await client.put(path, headers=headers, json=payload(second.json()))).status_code == 403
    third = await consent(client, headers)
    assert third.status_code == 201
    assert (
        await client.put(f"{PATH}/{uuid4()}", headers=headers, json=payload(third.json()))
    ).status_code == 201


@pytest.mark.parametrize("regrant", [False, True])
async def test_consent_changes_while_upload_waits_for_owner_lock(client, session_factory, regrant):
    profile, headers = await owner(client)
    grant = await consent(client, headers)
    assert grant.status_code == 201
    data = payload(grant.json())
    path = f"{PATH}/{uuid4()}"
    upload = None
    try:
        async with session_factory() as blocker:
            await blocker.scalar(
                select(AnonymousProfile.id).where(AnonymousProfile.id == profile).with_for_update()
            )
            # Commit a revocation (and optionally a new grant) while the old
            # upload is waiting for the same lock used by record_consent_event.
            now = datetime.now(UTC)
            blocker.add(
                ConsentEvent(
                    profile_id=profile,
                    consent_type=ConsentType.WELLBEING_HISTORY,
                    action=ConsentAction.REVOKED,
                    notice_version=settings.wellbeing_notice_version,
                    occurred_at=now,
                )
            )
            if regrant:
                blocker.add(
                    ConsentEvent(
                        profile_id=profile,
                        consent_type=ConsentType.WELLBEING_HISTORY,
                        action=ConsentAction.GRANTED,
                        notice_version=settings.wellbeing_notice_version,
                        occurred_at=now + timedelta(microseconds=1),
                    )
                )
            await blocker.flush()
            upload = asyncio.create_task(client.put(path, headers=headers, json=data))

            async def wait_for_lock():
                async with session_factory() as observer:
                    while True:
                        waiting = await observer.scalar(
                            text(
                                "SELECT count(*) FROM pg_stat_activity "
                                "WHERE datname = current_database() AND wait_event_type = 'Lock' "
                                "AND query ILIKE '%anonymous_profiles%'"
                                "AND query ILIKE '%FOR UPDATE%'"
                            )
                        )
                        await observer.rollback()
                        if waiting:
                            return
                        await asyncio.sleep(0.02)

            await asyncio.wait_for(wait_for_lock(), timeout=15)
            await blocker.commit()
        response = await asyncio.wait_for(upload, timeout=15)
        assert response.status_code == 403, response.text
        assert (await client.get(path, headers=headers)).status_code == 404
    finally:
        if upload is not None and not upload.done():
            upload.cancel()
            await asyncio.gather(upload, return_exceptions=True)


async def test_concurrent_lost_response_replay_conflict_and_owner_isolation(
    client, session_factory
):
    profile, headers = await owner(client)
    _, other_headers = await owner(client)
    grant = await consent(client, headers)
    assert grant.status_code == 201
    identifier = uuid4()
    path = f"{PATH}/{identifier}"
    data = payload(grant.json())
    replies = await asyncio.gather(
        *(client.put(path, headers=headers, json=data) for _ in range(3))
    )
    assert [r.status_code for r in replies] == [201] * 3
    assert all(r.json() == replies[0].json() for r in replies)
    assert (await client.put(path, headers=headers, json={**data, "mood": 1})).status_code == 409
    assert (await client.get(path, headers=other_headers)).status_code == 404
    assert (await client.delete(path, headers=other_headers)).status_code == 204
    assert (await client.get(path, headers=headers)).status_code == 200
    assert (await client.get(PATH, headers=other_headers)).json() == []
    assert (await client.get(PATH + "/export", headers=other_headers)).json()["check_ins"] == []
    # Client IDs are scoped to the profile, even when two devices choose the same UUID.
    other_grant = await consent(client, other_headers)
    assert (await client.put(path, headers=other_headers, json=data)).status_code == 403
    assert (
        await client.put(path, headers=other_headers, json=payload(other_grant.json()))
    ).status_code == 201
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(WellbeingCheckIn)
                .where(WellbeingCheckIn.profile_id == profile)
            )
            == 1
        )
    assert (await client.delete(path, headers=headers)).status_code == 204
    assert (await client.delete(path, headers=headers)).status_code == 204
    assert (await client.get(path, headers=headers)).status_code == 404
    assert (await client.get(path, headers=other_headers)).status_code == 200


async def test_range_pagination_export_and_full_profile_cascade(client, session_factory):
    profile, headers = await owner(client)
    grant = await consent(client, headers)
    assert grant.status_code == 201
    start = datetime.now(UTC) - timedelta(days=2)
    # Seed historical authorization to exercise real timestamp/range semantics.
    async with session_factory() as db:
        event = await db.scalar(
            select(ConsentEvent).where(
                ConsentEvent.profile_id == profile,
                ConsentEvent.consent_type == ConsentType.WELLBEING_HISTORY,
            )
        )
        assert event is not None
        event.occurred_at = start - timedelta(seconds=1)
        await db.commit()
    proof = {**grant.json(), "occurred_at": (start - timedelta(seconds=1)).isoformat()}
    ids = []
    for hour in range(3):
        identifier = str(uuid4())
        ids.append(identifier)
        response = await client.put(
            f"{PATH}/{identifier}",
            headers=headers,
            json=payload(proof, recorded_at=(start + timedelta(hours=hour)).isoformat()),
        )
        assert response.status_code == 201
    query = {
        "since": start.isoformat(),
        "until": (start + timedelta(hours=2)).isoformat(),
        "limit": 1,
        "offset": 1,
    }
    listed = await client.get(PATH, headers=headers, params=query)
    assert listed.status_code == 200
    assert listed.headers["x-total-count"] == "2"
    assert [row["id"] for row in listed.json()] == [ids[0]]
    exported = await client.get(PATH + "/export", headers=headers, params=query)
    assert exported.headers["x-total-count"] == "2"
    assert exported.json() == {"schema_version": "wellbeing-v1", "check_ins": listed.json()}
    assert set(listed.json()[0]) == {"id", "recorded_at", "time_zone", "mood", "energy"}
    response = await client.delete("/api/v1/profiles/me", headers=headers)
    assert response.status_code == 200
    assert (await client.get(PATH, headers=headers)).status_code == 401
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(WellbeingCheckIn)
                .where(WellbeingCheckIn.profile_id == profile)
            )
            == 0
        )
        assert (
            await db.scalar(
                select(func.count())
                .select_from(ConsentEvent)
                .where(ConsentEvent.profile_id == profile)
            )
            == 0
        )


@pytest.mark.parametrize(
    "change",
    [
        {"note": "private"},
        {"mood": True},
        {"energy": "3"},
        {"time_zone": "local"},
        {"recorded_at": "2026-11-10T12:00:00"},
        {"recorded_at": (datetime.now(UTC) - timedelta(days=91)).isoformat()},
        {"recorded_at": (datetime.now(UTC) + timedelta(hours=1)).isoformat()},
    ],
)
async def test_http_rejects_invalid_and_expired_values(client, change):
    _, headers = await owner(client)
    grant = await consent(client, headers)
    assert grant.status_code == 201
    assert (
        await client.put(f"{PATH}/{uuid4()}", headers=headers, json=payload(grant.json(), **change))
    ).status_code == 422


async def test_retention_hides_expired_and_purges_only_expired(client, session_factory):
    profile, headers = await owner(client)
    expired = uuid4()
    fresh = uuid4()
    async with session_factory() as db:
        db.add_all(
            [
                WellbeingCheckIn(
                    id=expired,
                    profile_id=profile,
                    recorded_at=datetime.now(UTC) - timedelta(days=91),
                    time_zone="UTC",
                    mood=1,
                    energy=1,
                ),
                WellbeingCheckIn(
                    id=fresh,
                    profile_id=profile,
                    recorded_at=datetime.now(UTC) - timedelta(days=1),
                    time_zone="UTC",
                    mood=5,
                    energy=5,
                ),
            ]
        )
        await db.commit()
    assert (await client.get(f"{PATH}/{expired}", headers=headers)).status_code == 404
    assert [r["id"] for r in (await client.get(PATH, headers=headers)).json()] == [str(fresh)]
    async with session_factory() as db:
        await purge_expired(db)
        assert await db.get(WellbeingCheckIn, (expired, profile)) is None
        assert await db.get(WellbeingCheckIn, (fresh, profile)) is not None


def test_migration_preserves_p11_data_and_round_trips(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261110_0018")
    tables = [n for n in sa.inspect(database.engine).get_table_names() if n != "alembic_version"]
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    with database.engine.begin() as db:
        db.execute(profiles.insert().values(id=uuid4(), improvement_areas=[]))
    before = snapshot(database.engine, tables)
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, tables) == before
    command.downgrade(database.config, "20261110_0018")
    assert snapshot(database.engine, tables) == before
    assert "wellbeing_check_ins" not in sa.inspect(database.engine).get_table_names()
    command.upgrade(database.config, "head")
    command.check(database.config)


async def test_legacy_client_cannot_grant_current_notice_or_restore_revoked_consent(client):
    _, headers = await owner(client)
    endpoint = "/api/v1/privacy/consent-events"
    state_path = "/api/v1/privacy/consents"
    required = settings.wellbeing_notice_version
    body = {
        "consent_type": "wellbeing_history",
        "action": "granted",
        "notice_version": required,
    }

    async def state():
        response = await client.get(state_path, headers=headers)
        assert response.status_code == 200
        return next(s for s in response.json() if s["consent_type"] == "wellbeing_history")

    before = (await client.get(endpoint, headers=headers)).json()
    for extra in ({}, {"presented_notice_version": "wellbeing-v1"}):
        rejected = await client.post(endpoint, headers=headers, json={**body, **extra})
        assert rejected.status_code == 409
        assert (await state())["is_active"] is False
    assert (await client.get(endpoint, headers=headers)).json() == before

    valid = {**body, "presented_notice_version": required, "client_event_id": str(uuid4())}
    granted = await client.post(endpoint, headers=headers, json=valid)
    assert granted.status_code == 201
    assert (await state())["is_active"] is True
    # Old clients can still revoke, even with an obsolete version.
    revoked = await client.post(
        endpoint,
        headers=headers,
        json={**body, "action": "revoked", "notice_version": "wellbeing-v1"},
    )
    assert revoked.status_code == 201
    history = (await client.get(endpoint, headers=headers)).json()
    replies = await asyncio.gather(
        client.post(endpoint, headers=headers, json=body),
        client.post(endpoint, headers=headers, json=valid),
    )
    assert [reply.status_code for reply in replies] == [409, 201]
    assert replies[1].json()["id"] == granted.json()["id"]
    assert (await state())["is_active"] is False
    assert (await client.get(endpoint, headers=headers)).json() == history
