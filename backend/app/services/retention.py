"""Configured-database maintenance only; never called as an HTTP side effect."""

from datetime import datetime, timedelta
from typing import Any

from sqlalchemy import delete, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.base import utc_now
from app.domain.enums import ConsentAction, ConsentType
from app.models import (
    AcceptanceShadow,
    AnonymousProfile,
    AnonymousSession,
    ConsentEvent,
    DeletionReceipt,
    ExerciseExecution,
    FocusSession,
    UsageMetric,
    WellbeingCheckIn,
)
from app.services.consents import (
    acceptance_privacy_restriction,
    current_notice_version,
    shadow_notice_is_current,
)
from app.services.privacy import subject_digest


async def purge_expired(db: AsyncSession, *, now: datetime | None = None) -> dict[str, int]:
    now = now or utc_now()
    cutoff = now - timedelta(days=90)
    predicates: list[tuple[type[Any], Any]] = [
        (
            AcceptanceShadow,
            (AcceptanceShadow.oldest_window_end < cutoff) | ~shadow_notice_is_current(),
        ),
        (UsageMetric, UsageMetric.window_end < cutoff),
        (ExerciseExecution, ExerciseExecution.ended_at < cutoff),
        (FocusSession, FocusSession.ended_at < cutoff),
        (WellbeingCheckIn, WellbeingCheckIn.recorded_at < cutoff),
        (
            DeletionReceipt,
            (DeletionReceipt.completed_at < now - timedelta(days=30))
            & DeletionReceipt.subject_digest.is_(None),
        ),
    ]
    counts: dict[str, int] = {}
    for model, predicate in predicates:
        result = await db.execute(delete(model).where(predicate))
        counts[model.__tablename__] = int(getattr(result, "rowcount", 0))
    # Retain only the minimal private restore safeguard after key expiration.
    await db.execute(
        update(DeletionReceipt)
        .where(DeletionReceipt.completed_at < now - timedelta(days=30))
        .values(recovery_key_hash=None)
    )
    await db.commit()
    return counts


async def privacy_restrictions(db: AsyncSession) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = [
        {
            "subject_digest": row.subject_digest,
            "reason": "profile_deleted",
            "occurred_at": row.completed_at.isoformat(),
        }
        for row in (
            await db.scalars(
                select(DeletionReceipt).where(DeletionReceipt.subject_digest.is_not(None))
            )
        ).all()
        if row.subject_digest is not None
    ]
    rows.extend(
        {
            "subject_digest": subject_digest(row.profile_id),
            "reason": (
                "training_revoked"
                if row.consent_type == ConsentType.MODEL_TRAINING
                else "usage_authorization_restricted"
            ),
            "occurred_at": row.occurred_at.isoformat(),
        }
        for row in (
            await db.scalars(select(ConsentEvent).where(acceptance_privacy_restriction()))
        ).all()
    )
    return rows


async def apply_restore_restrictions(db: AsyncSession, restrictions: list[dict[str, str]]) -> int:
    """Run before exposing a restored backup. All restored credentials are revoked."""
    import re

    deleted_digests = set(
        await db.scalars(
            select(DeletionReceipt.subject_digest).where(
                DeletionReceipt.subject_digest.is_not(None)
            )
        )
    )
    for item in restrictions:
        if not re.fullmatch(r"[0-9a-f]{64}", item.get("subject_digest", "")) or item.get(
            "reason"
        ) not in {"profile_deleted", "training_revoked", "usage_authorization_restricted"}:
            raise ValueError("Invalid private privacy ledger")
        at = datetime.fromisoformat(item["occurred_at"])
        if at.tzinfo is None:
            raise ValueError("Ledger timestamps must be aware")
        if item["reason"] == "profile_deleted" and item["subject_digest"] not in deleted_digests:
            db.add(
                DeletionReceipt(
                    subject_digest=item["subject_digest"], requested_at=at, completed_at=at
                )
            )
            deleted_digests.add(item["subject_digest"])
    await db.flush()
    deleted = 0
    for profile in (await db.scalars(select(AnonymousProfile))).all():
        if subject_digest(profile.id) in deleted_digests:
            await db.delete(profile)
            deleted += 1
    await db.flush()
    await db.execute(delete(AcceptanceShadow))
    await db.execute(update(AnonymousSession).values(revoked_at=utc_now()))
    for profile_id in (await db.scalars(select(AnonymousProfile.id))).all():
        for kind in (
            ConsentType.USAGE_METRICS_PROCESSING,
            ConsentType.MODEL_TRAINING,
            ConsentType.WELLBEING_HISTORY,
        ):
            db.add(
                ConsentEvent(
                    profile_id=profile_id,
                    consent_type=kind,
                    action=ConsentAction.REVOKED,
                    notice_version=current_notice_version(kind),
                    occurred_at=utc_now(),
                )
            )
    await db.commit()
    return deleted
