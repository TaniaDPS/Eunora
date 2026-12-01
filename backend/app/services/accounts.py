"""Credential authentication reuses profile-scoped opaque sessions and consent history."""

import asyncio
import base64
import hashlib
import hmac
import secrets
from collections.abc import Callable
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from starlette.concurrency import run_in_threadpool

from app.core.errors import AppError, ConflictError
from app.core.security import hash_session_token
from app.models import AnonymousSession
from app.models.accounts import Account
from app.schemas.accounts import AccountRead, AccountSession, EmailCredentials, EmailLogin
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


async def register(db: AsyncSession, owner: UUID, payload: EmailCredentials) -> Account:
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
    account = Account(
        profile_id=owner,
        email=payload.email,
        password_hash=await _password_job(password_hash, payload.password.get_secret_value()),
    )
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
    valid = await _password_job(
        password_matches,
        payload.password.get_secret_value(),
        account.password_hash if account else None,
    )
    if account is None or not valid:
        raise AppError(401, "invalid_credentials", "Correo o contraseña incorrectos.")
    return await session_for(db, account, payload.client_session_token)
