import hashlib
import hmac

from fastapi import Request
from fastapi.params import Depends as DependsParameter
from sqlalchemy import case, delete, func, or_, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncEngine, AsyncSession

from app.api.dependencies import (
    CurrentAnonymousSession,
    CurrentProfile,
    DatabaseSession,
)
from app.core.config import settings
from app.core.errors import AppError
from app.models import RateLimitBucket

# Este valor solo optimiza la limpieza. Los contadores siempre
# permanecen en PostgreSQL, nunca en memoria del worker.
_last_cleanup_at = 0


def _enabled() -> bool:
    return settings.app_env == "production" or settings.rate_limit_enabled


def _subject_digest(scope: str, subject: str) -> str:
    key = settings.rate_limit_secret.get_secret_value().encode("utf-8")
    message = f"{scope}:{subject}".encode()

    return hmac.new(key, message, hashlib.sha256).hexdigest()


async def enforce_rate_limit(
    db: AsyncSession,
    *,
    scope: str,
    subject: str,
    max_requests: int,
    window_seconds: int,
    force: bool = False,
) -> None:
    if not force and not _enabled():
        return

    if max_requests < 1 or window_seconds < 1:
        raise ValueError("rate-limit configuration must be positive")

    bind = db.bind

    if not isinstance(bind, AsyncEngine):
        raise AppError(
            503,
            "rate_limit_unavailable",
            "Request protection is temporarily unavailable",
        )

    global _last_cleanup_at

    digest = _subject_digest(scope, subject)
    accepted_count: int | None = None
    retry_after = window_seconds
    cleanup_at: int | None = None

    try:
        # Transacción independiente de la operación protegida.
        # Un error posterior no devuelve al usuario su cuota.
        async with bind.begin() as connection:
            epoch = await connection.scalar(select(func.extract("epoch", func.clock_timestamp())))
            if epoch is None:
                raise AppError(
                    503,
                    "rate_limit_unavailable",
                    "Request protection is temporarily unavailable",
                )

            current_epoch = int(epoch)
            window_start = current_epoch - current_epoch % window_seconds
            retry_after = window_start + window_seconds - current_epoch

            statement = insert(RateLimitBucket).values(
                scope=scope,
                subject_digest=digest,
                window_start=window_start,
                requests=1,
            )

            limited_statement = statement.on_conflict_do_update(
                index_elements=[
                    RateLimitBucket.scope,
                    RateLimitBucket.subject_digest,
                ],
                set_={
                    "window_start": window_start,
                    "requests": case(
                        (
                            RateLimitBucket.window_start == window_start,
                            RateLimitBucket.requests + 1,
                        ),
                        else_=1,
                    ),
                },
                where=or_(
                    RateLimitBucket.window_start != window_start,
                    RateLimitBucket.requests < max_requests,
                ),
            ).returning(RateLimitBucket.requests)

            accepted_count = await connection.scalar(limited_statement)

            # El borrado no interviene en el conteo. Se ejecuta
            # como máximo aproximadamente una vez por hora por worker.
            if current_epoch - _last_cleanup_at >= 3600:
                await connection.execute(
                    delete(RateLimitBucket).where(
                        RateLimitBucket.window_start < current_epoch - 172_800
                    )
                )
                cleanup_at = current_epoch

    except SQLAlchemyError as exc:
        # No continuar si no podemos comprobar la cuota.
        raise AppError(
            503,
            "rate_limit_unavailable",
            "Request protection is temporarily unavailable",
        ) from exc

    if cleanup_at is not None:
        _last_cleanup_at = cleanup_at

    if accepted_count is None:
        raise AppError(
            429,
            "rate_limit_exceeded",
            "Too many requests; retry later",
            headers={"Retry-After": str(retry_after)},
        )


async def limit_anonymous_session(
    request: Request,
    db: DatabaseSession,
) -> None:
    if not _enabled():
        return

    if request.client is None:
        raise AppError(
            503,
            "rate_limit_unavailable",
            "Client address is unavailable",
        )

    # No se confía en un X-Forwarded-For proporcionado por el cliente.
    subject = f"ip:{request.client.host}"

    await enforce_rate_limit(
        db,
        scope="anonymous-create-hour",
        subject=subject,
        max_requests=5,
        window_seconds=3600,
    )

    await enforce_rate_limit(
        db,
        scope="anonymous-create-day",
        subject=subject,
        max_requests=20,
        window_seconds=86_400,
    )


async def limit_session_rotation(
    session: CurrentAnonymousSession,
    db: DatabaseSession,
) -> None:
    await enforce_rate_limit(
        db,
        scope="session-rotation",
        subject=f"profile:{session.profile_id}",
        max_requests=10,
        window_seconds=3600,
    )


def profile_limit(
    scope: str,
    max_requests: int,
) -> DependsParameter:
    async def check(
        profile: CurrentProfile,
        db: DatabaseSession,
    ) -> None:
        await enforce_rate_limit(
            db,
            scope=scope,
            subject=f"profile:{profile.id}",
            max_requests=max_requests,
            window_seconds=3600,
        )

    return DependsParameter(check)
