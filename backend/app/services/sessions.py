from dataclasses import dataclass, field
from datetime import UTC, datetime
from uuid import UUID

from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AuthenticationError, ConflictError, NotFoundError
from app.core.security import hash_session_token, validate_session_token
from app.domain.enums import ConsentAction, ConsentType
from app.models import (
    AnonymousProfile,
    AnonymousSession,
    ConsentEvent,
    InterventionPreference,
)
from app.services.consents import validate_notice_version
from app.services.ownership import lock_owner


async def lock_active_session(db: AsyncSession, profile_id: UUID, session_id: UUID) -> None:
    try:
        await lock_owner(db, profile_id)
    except NotFoundError:
        raise AuthenticationError() from None

    # Read the session after locking the owner. Logout updates this same row.
    await require_active_session(db, profile_id, session_id, lock=True)


async def require_active_session(
    db: AsyncSession, profile_id: UUID, session_id: UUID, *, lock: bool = False
) -> None:
    query = select(AnonymousSession.id).where(
        AnonymousSession.id == session_id,
        AnonymousSession.profile_id == profile_id,
        AnonymousSession.revoked_at.is_(None),
    )
    if lock:
        query = query.with_for_update()
    if await db.scalar(query) is None:
        raise AuthenticationError()


@dataclass(frozen=True, slots=True)
class CreatedAnonymousSession:
    profile: AnonymousProfile
    token: str = field(repr=False)
    replayed: bool = False


async def _find_existing_session(
    db: AsyncSession,
    token: str,
    privacy_notice_version: str,
) -> CreatedAnonymousSession | None:
    session = await db.scalar(
        select(AnonymousSession)
        .where(AnonymousSession.token_hash == hash_session_token(token))
        .with_for_update()
    )

    if session is None:
        return None

    if session.revoked_at is not None:
        raise ConflictError("Session credential cannot be reused")

    profile = await db.scalar(
        select(AnonymousProfile).where(AnonymousProfile.id == session.profile_id)
    )

    if profile is None:
        raise ConflictError("Session credential cannot be reused")

    original_notice_version = await db.scalar(
        select(ConsentEvent.notice_version)
        .where(
            ConsentEvent.profile_id == session.profile_id,
            ConsentEvent.consent_type == ConsentType.PRIVACY_NOTICE,
            ConsentEvent.action == ConsentAction.ACKNOWLEDGED,
        )
        .order_by(
            ConsentEvent.occurred_at.asc(),
            ConsentEvent.id.asc(),
        )
        .limit(1)
    )

    if original_notice_version != privacy_notice_version:
        raise ConflictError("Session credential is associated with a different request")

    return CreatedAnonymousSession(
        profile=profile,
        token=token,
        replayed=True,
    )


async def create_anonymous_session(
    db: AsyncSession,
    privacy_notice_version: str,
    client_session_token: str,
) -> CreatedAnonymousSession:
    validate_notice_version(
        ConsentType.PRIVACY_NOTICE,
        privacy_notice_version,
    )
    validate_session_token(client_session_token)

    existing = await _find_existing_session(
        db,
        client_session_token,
        privacy_notice_version,
    )

    if existing is not None:
        return existing

    profile = AnonymousProfile()

    profile.sessions.append(AnonymousSession(token_hash=hash_session_token(client_session_token)))

    profile.intervention_preference = InterventionPreference()

    profile.consent_events.append(
        ConsentEvent(
            consent_type=ConsentType.PRIVACY_NOTICE,
            action=ConsentAction.ACKNOWLEDGED,
            notice_version=privacy_notice_version,
        )
    )

    try:
        db.add(profile)
        await db.commit()
    except IntegrityError:
        await db.rollback()

        # Otro request pudo crear la sesión con el mismo token.
        existing = await _find_existing_session(
            db,
            client_session_token,
            privacy_notice_version,
        )

        if existing is not None:
            return existing

        raise
    except BaseException:
        await db.rollback()
        raise

    await db.refresh(profile)

    return CreatedAnonymousSession(
        profile=profile,
        token=client_session_token,
        replayed=False,
    )


@dataclass(frozen=True, slots=True)
class RotatedAnonymousSession:
    profile_id: UUID
    token: str = field(repr=False)
    created_at: datetime


async def _revoke_active_session(
    db: AsyncSession,
    session_id: UUID,
    revoked_at: datetime,
) -> UUID:
    profile_id = await db.scalar(
        update(AnonymousSession)
        .where(
            AnonymousSession.id == session_id,
            AnonymousSession.revoked_at.is_(None),
        )
        .values(revoked_at=revoked_at)
        .returning(AnonymousSession.profile_id)
    )

    if profile_id is None:
        raise AuthenticationError()

    return profile_id


async def rotate_anonymous_session(
    db: AsyncSession,
    session: AnonymousSession,
    new_session_token: str,
) -> RotatedAnonymousSession:
    validate_session_token(new_session_token)

    try:
        # Serialize rotation with password reset; a revoked token cannot rotate.
        await lock_owner(db, session.profile_id)
        now = datetime.now(UTC)

        profile_id = await _revoke_active_session(
            db,
            session.id,
            now,
        )

        db.add(
            AnonymousSession(
                profile_id=profile_id,
                token_hash=hash_session_token(new_session_token),
                created_at=now,
            )
        )

        await db.flush()
        await db.commit()

    except BaseException:
        await db.rollback()
        raise

    return RotatedAnonymousSession(
        profile_id=profile_id,
        token=new_session_token,
        created_at=now,
    )


async def revoke_anonymous_session(
    db: AsyncSession,
    session: AnonymousSession,
) -> None:
    try:
        await _revoke_active_session(
            db,
            session.id,
            datetime.now(UTC),
        )
        await db.commit()
    except BaseException:
        await db.rollback()
        raise
