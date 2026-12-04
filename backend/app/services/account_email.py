"""Profile-bound registration proofs and one-time password reset challenges."""

import hashlib
import hmac
import logging
import secrets
from datetime import UTC, datetime, timedelta
from uuid import UUID

from sqlalchemy import select, update
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncEngine, AsyncSession, async_sessionmaker
from starlette.concurrency import run_in_threadpool

from app.api.rate_limits import enforce_rate_limit
from app.core import gmail_mail
from app.core.config import settings
from app.core.errors import AppError, ConflictError, NotFoundError
from app.db.base import utc_now
from app.models import Account, AccountVerificationCode, AnonymousSession
from app.schemas.accounts import EmailCodeConfirm, PasswordResetConfirm
from app.services.ownership import lock_owner

VERIFY = "verify_email"
RESET = "reset_password"
MAX_ATTEMPTS = 5
CODE_LIFETIME = timedelta(minutes=10)
logger = logging.getLogger(__name__)


def require_enabled() -> None:
    if not settings.email_auth_enabled:
        raise AppError(503, "email_auth_unavailable", "Esta función aún no está disponible.")


def _digest(*parts: str) -> str:
    return hmac.new(
        settings.email_code_secret.get_secret_value().encode(),
        "\0".join(parts).encode(),
        hashlib.sha256,
    ).hexdigest()


def _email_digest(email: str) -> str:
    return _digest("email", email)


def _code_digest(owner: UUID, purpose: str, email: str, code: str) -> str:
    return _digest("code", str(owner), purpose, email, code)


def _utc(value: datetime) -> datetime:
    # SQLite unit fixtures omit tzinfo; production PostgreSQL uses timestamptz.
    return value.replace(tzinfo=UTC) if value.tzinfo is None else value


def _invalid_code() -> AppError:
    return AppError(401, "invalid_email_code", "El código no es válido o ha vencido.")


async def _challenge(db: AsyncSession, owner: UUID, purpose: str) -> AccountVerificationCode | None:
    return await db.get(AccountVerificationCode, (owner, purpose), populate_existing=True)


async def _issue(
    db: AsyncSession, owner: UUID, purpose: str, email: str, *, send_now: bool = True
) -> str:
    now = utc_now()
    previous = await _challenge(db, owner, purpose)
    if previous is not None and now - _utc(previous.created_at) < timedelta(seconds=60):
        raise AppError(
            429,
            "email_code_cooldown",
            "Espera un minuto antes de solicitar otro código.",
            headers={"Retry-After": "60"},
        )
    # The caller holds the owner lock and has checked eligibility. A resend
    # during cooldown or an ineligible account must not consume this quota.
    # Reserve before generating/sending; a provider failure may still have
    # accepted the message, so the reservation is not refunded.
    await enforce_rate_limit(
        db,
        scope="email-code-daily",
        subject="global",
        max_requests=100,
        window_seconds=86_400,
        force=True,
    )
    now = utc_now()
    code = f"{secrets.randbelow(1_000_000):06d}"
    row = previous or AccountVerificationCode(profile_id=owner, purpose=purpose)
    row.email_digest = _email_digest(email)
    row.code_digest = _code_digest(owner, purpose, email, code)
    row.created_at = now
    row.expires_at = now + CODE_LIFETIME
    row.confirmed_at = None
    row.failed_attempts = 0
    if previous is None:
        db.add(row)
    try:
        # Keep the owner lock while issuing so concurrent resends cannot reorder codes.
        await db.flush()
        if send_now:
            await run_in_threadpool(gmail_mail.send_code, email, code, purpose)
        await db.commit()
    except AppError:
        await db.rollback()
        raise
    return code


async def _validate(
    db: AsyncSession, owner: UUID, purpose: str, payload: EmailCodeConfirm
) -> AccountVerificationCode:
    row = await _challenge(db, owner, purpose)
    if (
        row is None
        or row.confirmed_at is not None
        or row.failed_attempts >= MAX_ATTEMPTS
        or utc_now() >= _utc(row.expires_at)
        or not hmac.compare_digest(row.email_digest, _email_digest(payload.email))
    ):
        raise _invalid_code()
    if not hmac.compare_digest(
        row.code_digest,
        _code_digest(owner, purpose, payload.email, payload.code.get_secret_value()),
    ):
        row.failed_attempts += 1
        # Persist attempts even though the HTTP response is an error.
        await db.commit()
        raise _invalid_code()
    return row


async def verification_status(db: AsyncSession, owner: UUID) -> bool:
    account = await db.get(Account, owner)
    return bool(
        account and (account.google_sub is not None or account.email_verified_at is not None)
    )


async def _verification_account(db: AsyncSession, owner: UUID, email: str) -> Account | None:
    account = await db.get(Account, owner, populate_existing=True)
    if account is not None:
        if account.email != email or account.google_sub is not None:
            raise ConflictError("Utiliza el correo de tu cuenta registrada.")
        if account.email_verified_at is not None:
            raise ConflictError("Este correo ya está verificado.")
    return account


async def request_verification(db: AsyncSession, owner: UUID, email: str) -> None:
    require_enabled()
    await lock_owner(db, owner)
    await _verification_account(db, owner, email)
    await _issue(db, owner, VERIFY, email)


async def confirm_verification(db: AsyncSession, owner: UUID, payload: EmailCodeConfirm) -> None:
    require_enabled()
    await lock_owner(db, owner)
    account = await _verification_account(db, owner, payload.email)
    row = await _validate(db, owner, VERIFY, payload)
    row.confirmed_at = utc_now()
    # Existing traditional accounts retain their data and sessions.
    if account is not None:
        account.email_verified_at = row.confirmed_at
        await db.delete(row)
    await db.commit()


async def consume_registration_proof(db: AsyncSession, owner: UUID, email: str) -> datetime:
    """Caller holds the owner lock and commits with the new account."""
    row = await _challenge(db, owner, VERIFY)
    if (
        row is None
        or row.confirmed_at is None
        or utc_now() >= _utc(row.expires_at)
        or not hmac.compare_digest(row.email_digest, _email_digest(email))
    ):
        raise ConflictError("Verifica tu correo antes de crear la cuenta.")
    verified_at = row.confirmed_at
    await db.delete(row)
    return verified_at


async def _reset_account(db: AsyncSession, email: str, *, detailed: bool = False) -> Account | None:
    account = await db.scalar(select(Account).where(Account.email == email))
    if account is None:
        if detailed:
            raise AppError(409, "account_not_found", "Este correo no está registrado.")
        return None
    try:
        await lock_owner(db, account.profile_id)
    except NotFoundError:
        if detailed:
            raise AppError(409, "account_not_found", "Este correo no está registrado.") from None
        return None
    account = await db.get(Account, account.profile_id, populate_existing=True)
    if account is None or account.email != email:
        if detailed:
            raise AppError(409, "account_not_found", "Este correo no está registrado.")
        return None
    if account.google_sub is not None or account.password_hash is None:
        if detailed:
            raise AppError(409, "account_uses_google", "Inicia sesión con Google.")
        return None
    if account.email_verified_at is None:
        if detailed:
            raise AppError(409, "email_not_verified", "Verifica tu correo desde Cuenta y acceso.")
        return None
    return account


async def request_reset(db: AsyncSession, email: str) -> str | None:
    require_enabled()
    detailed = settings.auth_detailed_errors
    account = await _reset_account(db, email, detailed=detailed)
    if account is None:
        return None
    if detailed:
        # Only acknowledge success after Gmail accepts the message.
        await _issue(db, account.profile_id, RESET, email)
        return None
    try:
        # The public route already sent its generic response. Commit the
        # challenge before delivery, and release the owner lock first.
        return await _issue(db, account.profile_id, RESET, email, send_now=False)
    except AppError as exc:
        if exc.status_code != 429:
            raise
        return None


def reset_session_factory(db: AsyncSession) -> async_sessionmaker[AsyncSession]:
    bind = db.bind
    if not isinstance(bind, AsyncEngine):
        raise AppError(
            503, "rate_limit_unavailable", "Request protection is temporarily unavailable"
        )
    return async_sessionmaker(bind, expire_on_commit=False)


async def process_reset_request(factory: async_sessionmaker[AsyncSession], email: str) -> None:
    """Process public recovery after responding, with its own database session."""
    try:
        async with factory() as db:
            code = await request_reset(db, email)
        if code is not None:
            await run_in_threadpool(deliver_reset, email, code)
    except (AppError, SQLAlchemyError):
        # No addresses, provider responses or database exception details in logs.
        logger.warning("Password reset request temporarily unavailable")


def deliver_reset(email: str, code: str) -> None:
    try:
        gmail_mail.send_code(email, code, RESET)
    except AppError:
        # Requests are deliberately generic. No sensitive information is logged.
        logger.warning("Password reset email delivery unavailable")


async def verify_reset(db: AsyncSession, payload: EmailCodeConfirm) -> str:
    require_enabled()
    account = await _reset_account(db, payload.email)
    if account is None:
        raise _invalid_code()
    row = await _validate(db, account.profile_id, RESET, payload)
    token = secrets.token_urlsafe(32)
    now = utc_now()
    row.code_digest = _digest("reset-grant", str(account.profile_id), payload.email, token)
    row.confirmed_at = now
    row.expires_at = now + CODE_LIFETIME
    await db.commit()
    return token


async def confirm_reset(db: AsyncSession, payload: PasswordResetConfirm) -> None:
    from app.services.accounts import _password_job, password_hash

    require_enabled()
    account = await _reset_account(db, payload.email)
    if account is None:
        raise _invalid_code()
    row = await _challenge(db, account.profile_id, RESET)
    if (
        row is None
        or row.confirmed_at is None
        or utc_now() >= _utc(row.expires_at)
        or not hmac.compare_digest(row.email_digest, _email_digest(payload.email))
        or not hmac.compare_digest(
            row.code_digest,
            _digest(
                "reset-grant",
                str(account.profile_id),
                payload.email,
                payload.reset_token.get_secret_value(),
            ),
        )
    ):
        raise _invalid_code()
    account.password_hash = await _password_job(password_hash, payload.password.get_secret_value())
    await db.delete(row)
    await db.execute(
        update(AnonymousSession)
        .where(
            AnonymousSession.profile_id == account.profile_id,
            AnonymousSession.revoked_at.is_(None),
        )
        .values(revoked_at=utc_now())
    )
    await db.commit()
