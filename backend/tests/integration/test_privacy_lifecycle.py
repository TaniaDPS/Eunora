import asyncio
from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
from sqlalchemy import func, select, text

from app.core.security import generate_session_token, hash_session_token
from app.domain.enums import FocusOutcome
from app.models import (
    AnonymousProfile,
    AnonymousSession,
    ConsentEvent,
    DeletionReceipt,
    FocusSession,
    WellbeingCheckIn,
)
from app.services.privacy import subject_digest
from app.services.retention import apply_restore_restrictions, purge_expired
from tests.integration.test_intervention_responses import authorization, create_session

pytestmark = pytest.mark.integration


async def test_snapshot_export_and_concurrent_delete_cascade_with_recoverable_receipt(
    client,
    session_factory,
):
    profile, token = await create_session(client)
    other, other_token = await create_session(client)
    headers = authorization(token)
    now = datetime.now(UTC)
    async with session_factory() as db:
        db.add_all(
            [
                WellbeingCheckIn(
                    profile_id=profile,
                    id=uuid4(),
                    recorded_at=now,
                    time_zone="UTC",
                    mood=3,
                    energy=4,
                ),
                WellbeingCheckIn(
                    profile_id=other, id=uuid4(), recorded_at=now, time_zone="UTC", mood=1, energy=2
                ),
                FocusSession(
                    profile_id=profile,
                    category="study",
                    category_taxonomy_version="categories-provisional-v1",
                    planned_duration_seconds=600,
                ),
            ]
        )
        await db.commit()
    exported = await client.get("/api/v1/profiles/me/export", headers=headers)
    assert exported.status_code == 200, exported.text
    assert exported.json()["profile_id"] == str(profile)
    assert len(exported.json()["data"]["wellbeing_check_ins"]) == 1
    assert len(exported.json()["data"]["focus_sessions"]) == 1
    assert str(other) not in exported.text and token not in exported.text
    assert exported.headers["cache-control"] == "no-store"
    key = generate_session_token()
    replies = await asyncio.gather(
        *(
            client.delete("/api/v1/profiles/me", headers={**headers, "X-Deletion-Key": key})
            for _ in range(2)
        )
    )
    assert sum(r.status_code == 200 for r in replies) == 1
    assert all(r.status_code in {200, 401, 404} for r in replies)
    recovered = await client.get(
        "/api/v1/privacy/deletion-receipt", headers={"X-Deletion-Key": key}
    )
    assert recovered.status_code == 200
    assert (await client.get("/api/v1/profiles/me/export", headers=headers)).status_code == 401
    assert (
        await client.get("/api/v1/profiles/me/export", headers=authorization(other_token))
    ).status_code == 200
    async with session_factory() as db:
        for model in (AnonymousSession, FocusSession, WellbeingCheckIn, ConsentEvent):
            assert (
                await db.scalar(
                    select(func.count()).select_from(model).where(model.profile_id == profile)
                )
                == 0
            )
        assert (
            await db.scalar(
                select(DeletionReceipt.id).where(
                    DeletionReceipt.subject_digest == subject_digest(profile)
                )
            )
            is not None
        )
        assert await db.get(AnonymousProfile, other) is not None


async def test_export_uses_one_postgres_snapshot_even_when_other_connection_commits(
    session_factory,
):
    from app.services.profile_export import export_profile

    async with session_factory() as db:
        profile = AnonymousProfile()
        db.add(profile)
        await db.flush()
        session = AnonymousSession(
            profile_id=profile.id, token_hash=hash_session_token(generate_session_token())
        )
        db.add(session)
        await db.commit()
        identifier = profile.id
        original_execute = db.execute
        inserted = False

        async def execute(statement, *args, **kwargs):
            nonlocal inserted
            if not inserted and "anonymous_sessions" in str(statement):
                inserted = True
                async with session_factory() as writer:
                    writer.add(
                        WellbeingCheckIn(
                            profile_id=identifier,
                            id=uuid4(),
                            recorded_at=datetime.now(UTC),
                            time_zone="UTC",
                            mood=3,
                            energy=3,
                        )
                    )
                    await writer.commit()
            return await original_execute(statement, *args, **kwargs)

        db.execute = execute
        result = await export_profile(db, identifier, session.id)
        assert inserted
        assert result.data["wellbeing_check_ins"] == []
        assert (await db.scalar(text("SHOW transaction_read_only"))) == "on"
    async with session_factory() as db:
        assert (
            await db.scalar(
                select(func.count())
                .select_from(WellbeingCheckIn)
                .where(WellbeingCheckIn.profile_id == identifier)
            )
            == 1
        )


async def test_retention_preserves_active_focus_and_restore_reconciles_deleted_profiles(
    client,
    session_factory,
):
    deleted_profile, _ = await create_session(client)
    surviving_profile, surviving_token = await create_session(client)
    now = datetime.now(UTC)
    async with session_factory() as db:
        old = now - timedelta(days=91)
        active = FocusSession(
            profile_id=surviving_profile,
            category="study",
            category_taxonomy_version="categories-provisional-v1",
            planned_duration_seconds=600,
            started_at=old,
        )
        ended = FocusSession(
            profile_id=surviving_profile,
            category="study",
            category_taxonomy_version="categories-provisional-v1",
            planned_duration_seconds=600,
            started_at=old,
            ended_at=old + timedelta(minutes=10),
            outcome=FocusOutcome.COMPLETED,
        )
        history = WellbeingCheckIn(
            profile_id=surviving_profile,
            id=uuid4(),
            recorded_at=old,
            time_zone="UTC",
            mood=2,
            energy=3,
        )
        receipt = DeletionReceipt(requested_at=old, completed_at=old)
        db.add_all([active, ended, history, receipt])
        await db.commit()
        active_id = active.id
        counts = await purge_expired(db, now=now)
        assert counts["focus_sessions"] == 1
        assert counts["wellbeing_check_ins"] == 1
        assert counts["deletion_receipts"] == 1
        assert await db.get(FocusSession, active_id) is not None
        deleted = await apply_restore_restrictions(
            db,
            [
                {
                    "subject_digest": subject_digest(deleted_profile),
                    "reason": "profile_deleted",
                    "occurred_at": now.isoformat(),
                }
            ],
        )
        assert deleted == 1
        assert await db.get(AnonymousProfile, deleted_profile) is None
        assert await db.get(AnonymousProfile, surviving_profile) is not None
        assert (
            await db.scalar(
                select(func.count())
                .select_from(AnonymousSession)
                .where(
                    AnonymousSession.profile_id == surviving_profile,
                    AnonymousSession.revoked_at.is_(None),
                )
            )
            == 0
        )
    assert (
        await client.get("/api/v1/sessions/me", headers=authorization(surviving_token))
    ).status_code == 401
