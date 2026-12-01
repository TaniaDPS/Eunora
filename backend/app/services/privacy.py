import hashlib
from dataclasses import dataclass
from datetime import datetime, timedelta
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import ConflictError, NotFoundError
from app.core.security import hash_session_token, validate_session_token
from app.db.base import utc_now
from app.models import AnonymousProfile, DeletionReceipt
from app.services.ownership import lock_owner


@dataclass(frozen=True, slots=True)
class CompletedDeletion:
    receipt_id: UUID
    completed_at: datetime


def subject_digest(profile_id: UUID) -> str:
    return hashlib.sha256(b"eunora-privacy-v1\0" + profile_id.bytes).hexdigest()


def deletion_key_hash(key: str) -> str:
    return hash_session_token(validate_session_token(key))


async def lookup_deletion(db: AsyncSession, key: str) -> CompletedDeletion:
    row = await db.scalar(
        select(DeletionReceipt).where(
            DeletionReceipt.recovery_key_hash == deletion_key_hash(key),
            DeletionReceipt.completed_at >= utc_now() - timedelta(days=30),
        )
    )
    if row is None:
        raise NotFoundError("Deletion receipt")
    return CompletedDeletion(row.id, row.completed_at)


async def delete_profile_data(
    db: AsyncSession, profile: AnonymousProfile, recovery_key: str | None = None
) -> CompletedDeletion:
    await lock_owner(db, profile.id)
    recovery_hash = deletion_key_hash(recovery_key) if recovery_key else None
    if (
        recovery_hash
        and await db.scalar(
            select(DeletionReceipt.id).where(DeletionReceipt.recovery_key_hash == recovery_hash)
        )
        is not None
    ):
        raise ConflictError("Deletion recovery key already used")
    completed_at = utc_now()
    receipt = DeletionReceipt(
        requested_at=completed_at,
        completed_at=completed_at,
        recovery_key_hash=recovery_hash,
        subject_digest=subject_digest(profile.id),
    )
    db.add(receipt)
    await db.delete(profile)
    await db.commit()
    return CompletedDeletion(receipt_id=receipt.id, completed_at=completed_at)
