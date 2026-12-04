"""Credential authentication reuses profile-scoped opaque sessions and consent history."""

import asyncio
import base64
import hashlib
import hmac
import secrets
from collections.abc import Callable
from uuid import UUID, uuid4

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from starlette.concurrency import run_in_threadpool

from app.core.config import settings
from app.core.errors import AppError, ConflictError
from app.core.google_auth import verify_google_id_token
from app.core.security import hash_session_token
from app.domain.enums import ConsentAction, ConsentType
from app.models import AnonymousProfile, AnonymousSession, ConsentEvent, InterventionPreference
from app.models.accounts import Account
from app.schemas.accounts import (
    AccountRead,
    AccountSession,
    EmailLogin,
    EmailRegistration,
    GoogleAccountSession,
    GoogleLogin,
)
from app.services import account_email
from app.services.consents import validate_notice_version
from app.services.ownership import lock_owner

_password_work = asyncio.Semaphore(2)  # Bound memory-hard work on small Railway instances.


async def _password_job[T](function: Callable[..., T], *args: object) -> T:
    async with _password_work:
        return await run_in_threadpool(function, *args)


def password_hash(password: str, salt: bytes | None = None) -> str:
    salt = salt or secrets.token_bytes(16)
    digest = hashlib.scrypt(
        password.encode(), salt=salt, n=32768, r=8, p=3, maxmem=64 * 1024 * 1024
    )
    return "scrypt1$" + base64.b64encode(salt).decode() + "$" + base64.b64encode(digest).decode()


def password_matches(password: str, encoded: str | None) -> bool:
    # Same expensive work for an absent account, without leaking email existence.
    salt = b"\x00" * 16 if encoded is None else base64.b64decode(encoded.split("$")[1])
    candidate = password_hash(password, salt)
    return encoded is not None and hmac.compare_digest(candidate, encoded)


def account_read(account: Account) -> AccountRead:
    return AccountRead(profile_id=account.profile_id, email=account.email)


async def register(db: AsyncSession, owner: UUID, payload: EmailRegistration) -> Account:
    await lock_owner(db, owner)
    existing = await db.scalar(select(Account).where(Account.email == payload.email))
    if existing is not None:
        if existing.profile_id == owner and await _password_job(
            password_matches, payload.password.get_secret_value(), existing.password_hash
        ):
            return existing
        raise ConflictError(
            "No pudimos registrar esta cuenta. Inicia sesión o utiliza otro correo."
        )
    if await db.get(Account, owner) is not None:
        raise ConflictError("Este perfil ya tiene una cuenta vinculada.")
    verified_at = (
        await account_email.consume_registration_proof(db, owner, payload.email)
        if settings.email_auth_enabled
        else None
    )
    account = Account(
        profile_id=owner,
        email=payload.email,
        email_verified_at=verified_at,
        password_hash=await _password_job(password_hash, payload.password.get_secret_value()),
    )
    if payload.display_name is not None:
        profile = await db.get(AnonymousProfile, owner)
        if profile is not None:
            profile.display_name = payload.display_name
    db.add(account)
    await db.commit()
    await db.refresh(account)
    return account


async def session_for(db: AsyncSession, account: Account, token: str) -> AccountSession:
    await lock_owner(db, account.profile_id)
    existing = await db.scalar(
        select(AnonymousSession).where(AnonymousSession.token_hash == hash_session_token(token))
    )
    if existing is not None:
        if existing.profile_id != account.profile_id or existing.revoked_at is not None:
            raise ConflictError("La credencial de sesión no puede reutilizarse.")
    else:
        db.add(
            AnonymousSession(profile_id=account.profile_id, token_hash=hash_session_token(token))
        )
        await db.commit()
    return AccountSession(**account_read(account).model_dump(), session_token=token)


async def login(db: AsyncSession, payload: EmailLogin) -> AccountSession:
    account = await db.scalar(select(Account).where(Account.email == payload.email))
    if account is not None:
        # Serialize password checks with reset, so an old password cannot create a new session.
        await lock_owner(db, account.profile_id)
        account = await db.get(Account, account.profile_id, populate_existing=True)
    valid = await _password_job(
        password_matches,
        payload.password.get_secret_value(),
        account.password_hash if account else None,
    )
    if account is None or not valid:
        if settings.auth_detailed_errors:
            if account is None:
                raise AppError(401, "account_not_found", "Este correo no está registrado.")
            if account.google_sub is not None:
                raise AppError(401, "account_uses_google", "Inicia sesión con Google.")
            raise AppError(401, "incorrect_password", "La contraseña es incorrecta.")
        raise AppError(401, "invalid_credentials", "Correo o contraseña incorrectos.")
    return await session_for(db, account, payload.client_session_token)


async def login_google(
    db: AsyncSession, payload: GoogleLogin, owner: UUID | None = None
) -> GoogleAccountSession:
    identity = await run_in_threadpool(verify_google_id_token, payload.id_token.get_secret_value())
    validate_notice_version(ConsentType.PRIVACY_NOTICE, payload.privacy_notice_version)
    account = await db.scalar(select(Account).where(Account.google_sub == identity.sub))
    if account is not None:
        if owner is not None and owner != account.profile_id:
            raise ConflictError("Esta cuenta de Google pertenece a otro perfil. Inicia sesión.")
        session = await session_for(db, account, payload.client_session_token)
        return GoogleAccountSession(**session.model_dump())

    # Never grant access to an email/password account based on email alone.
    if await db.scalar(select(Account).where(Account.email == identity.email)) is not None:
        raise ConflictError("Este correo ya está registrado. Inicia sesión con tu cuenta original.")

    token_hash = hash_session_token(payload.client_session_token)
    if await db.scalar(select(AnonymousSession).where(AnonymousSession.token_hash == token_hash)):
        raise ConflictError("La credencial de sesión no puede reutilizarse.")

    requested_owner = owner
    try:
        if owner is not None:
            await lock_owner(db, owner)
            if await db.get(Account, owner) is not None:
                raise ConflictError("Este perfil ya tiene una cuenta vinculada.")
            profile = await db.get(AnonymousProfile, owner)
            if profile is not None:
                profile.display_name = payload.display_name or identity.display_name
        else:
            # Create the profile and Google account in the same transaction.
            owner = uuid4()
            profile = AnonymousProfile(id=owner, display_name=identity.display_name)
            profile.intervention_preference = InterventionPreference()
            profile.consent_events.append(
                ConsentEvent(
                    consent_type=ConsentType.PRIVACY_NOTICE,
                    action=ConsentAction.ACKNOWLEDGED,
                    notice_version=payload.privacy_notice_version,
                )
            )
            db.add(profile)
            await db.flush()
        account = Account(
            profile_id=owner, email=identity.email, google_sub=identity.sub, password_hash=None
        )
        db.add(account)
        db.add(AnonymousSession(profile_id=owner, token_hash=token_hash))
        await db.commit()
    except IntegrityError:
        await db.rollback()
        # Concurrent creation may have won. Only the verified subject can recover it.
        account = await db.scalar(select(Account).where(Account.google_sub == identity.sub))
        if account is None or (
            requested_owner is not None and account.profile_id != requested_owner
        ):
            raise ConflictError(
                "La cuenta ya está vinculada. Reintenta el inicio de sesión."
            ) from None
        session = await session_for(db, account, payload.client_session_token)
        return GoogleAccountSession(**session.model_dump())
    return GoogleAccountSession(
        **account_read(account).model_dump(),
        session_token=payload.client_session_token,
        created=True,
    )
