from datetime import datetime, timedelta
from uuid import UUID

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.sql import Select

from app.core.errors import AppError, ConflictError, NotFoundError
from app.db.base import utc_now
from app.domain.enums import ConsentType
from app.models.wellbeing import WellbeingCheckIn
from app.schemas.wellbeing import WellbeingCheckInCreate
from app.services.consents import consent_is_active
from app.services.ownership import lock_owner

RETENTION = timedelta(days=90)


def history_statement(
    profile_id: UUID, since: datetime | None, until: datetime | None
) -> Select[tuple[WellbeingCheckIn]]:
    now = utc_now()
    lower = since if since is not None else now - RETENTION
    upper = until if until is not None else now + timedelta(seconds=2)
    if lower >= upper or upper - lower > RETENTION + timedelta(seconds=2):
        raise AppError(422, "invalid_range", "Expected an increasing range of at most 90 days")
    return (
        select(WellbeingCheckIn)
        .where(
            WellbeingCheckIn.profile_id == profile_id,
            WellbeingCheckIn.recorded_at >= max(lower, now - RETENTION),
            WellbeingCheckIn.recorded_at < upper,
        )
        .order_by(WellbeingCheckIn.recorded_at.desc(), WellbeingCheckIn.id.desc())
    )


async def owned_check_in(db: AsyncSession, profile_id: UUID, check_in_id: UUID) -> WellbeingCheckIn:
    row = await db.get(WellbeingCheckIn, (check_in_id, profile_id), populate_existing=True)
    if row is None or row.recorded_at < utc_now() - RETENTION:
        raise NotFoundError("Wellbeing check-in")
    return row


async def save_check_in(
    db: AsyncSession, profile_id: UUID, check_in_id: UUID, payload: WellbeingCheckInCreate
) -> WellbeingCheckIn:
    await lock_owner(db, profile_id)
    if not await consent_is_active(db, profile_id, ConsentType.WELLBEING_HISTORY):
        raise AppError(403, "wellbeing_consent_required", "Active wellbeing consent is required")
    now = utc_now()
    if not now - RETENTION <= payload.recorded_at <= now + timedelta(seconds=2):
        raise AppError(422, "invalid_recorded_at", "Check-in must be within the last 90 days")
    values = payload.model_dump()
    row = await db.get(WellbeingCheckIn, (check_in_id, profile_id))
    if row is not None:
        if any(getattr(row, key) != value for key, value in values.items()):
            raise ConflictError("Check-in UUID already used with different data")
        return row
    row = WellbeingCheckIn(id=check_in_id, profile_id=profile_id, **values)
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return row


async def delete_check_in(db: AsyncSession, profile_id: UUID, check_in_id: UUID) -> None:
    await lock_owner(db, profile_id)
    await db.execute(
        delete(WellbeingCheckIn).where(
            WellbeingCheckIn.profile_id == profile_id, WellbeingCheckIn.id == check_in_id
        )
    )
    await db.commit()


async def purge_expired(db: AsyncSession) -> None:
    await db.execute(
        delete(WellbeingCheckIn).where(WellbeingCheckIn.recorded_at < utc_now() - RETENTION)
    )
    await db.commit()
