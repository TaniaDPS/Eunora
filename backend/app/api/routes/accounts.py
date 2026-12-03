from typing import Annotated

from fastapi import APIRouter, BackgroundTasks, Depends, Request, Response
from fastapi.security import HTTPAuthorizationCredentials

from app.api.dependencies import (
    CurrentProfile,
    DatabaseSession,
    bearer_scheme,
    get_current_profile,
)
from app.api.rate_limits import enforce_rate_limit
from app.api.responses import error_responses
from app.core.config import settings
from app.core.errors import AppError
from app.models.accounts import Account
from app.schemas.accounts import (
    AccountRead,
    AccountSession,
    EmailCodeAccepted,
    EmailCodeConfirm,
    EmailCodeRequest,
    EmailLogin,
    EmailRegistration,
    EmailVerificationStatus,
    GoogleAccountSession,
    GoogleLogin,
    PasswordResetAuthorization,
    PasswordResetConfirm,
)
from app.services import account_email, accounts


async def auth_limit(request: Request, response: Response, db: DatabaseSession) -> None:
    response.headers["Cache-Control"] = "no-store"
    if request.client is None:
        raise AppError(503, "client_unavailable", "No pudimos verificar el cliente.")
    await enforce_rate_limit(
        db,
        scope="account-auth",
        subject=f"ip:{request.client.host}",
        max_requests=10,
        window_seconds=60,
        force=settings.auth_detailed_errors,
    )


router = APIRouter(prefix="/auth", tags=["accounts"], dependencies=[Depends(auth_limit)])
ERRORS = error_responses(401, 409, 422, 429, 503)


@router.post("/register", response_model=AccountRead, status_code=201, responses=ERRORS)
async def register(
    payload: EmailRegistration, profile: CurrentProfile, db: DatabaseSession
) -> AccountRead:
    return accounts.account_read(await accounts.register(db, profile.id, payload))


@router.post("/login", response_model=AccountSession, responses=ERRORS)
async def login(payload: EmailLogin, db: DatabaseSession) -> AccountSession:
    return await accounts.login(db, payload)


@router.post(
    "/google",
    response_model=GoogleAccountSession,
    responses=ERRORS,
    openapi_extra={"security": [{}]},
)
async def google(
    payload: GoogleLogin,
    db: DatabaseSession,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer_scheme)],
) -> GoogleAccountSession:
    # A bearer is sent only when explicitly linking the current anonymous profile.
    profile = await get_current_profile(db, credentials) if credentials else None
    return await accounts.login_google(db, payload, profile.id if profile else None)


@router.get("/me", response_model=AccountRead, responses=error_responses(401, 404, 429, 503))
async def me(profile: CurrentProfile, db: DatabaseSession) -> AccountRead:
    account = await db.get(Account, profile.id)
    if account is None:
        raise AppError(
            404, "account_not_found", "Este perfil todavía no tiene una cuenta vinculada."
        )
    return accounts.account_read(account)


async def email_limit(
    db: DatabaseSession, request: Request, email: str, *, issue: bool, purpose: str
) -> None:
    account_email.require_enabled()
    if request.client is None:
        raise AppError(503, "client_unavailable", "No pudimos verificar el cliente.")
    scope = f"email-{purpose}-issue" if issue else f"email-{purpose}-confirm"
    for subject, maximum in (
        (f"email:{email}", 4 if issue else 20),
        (f"ip:{request.client.host}", 12 if issue else 40),
    ):
        await enforce_rate_limit(
            db,
            scope=scope,
            subject=subject,
            max_requests=maximum,
            window_seconds=3600,
            force=True,
        )
    if issue:
        await enforce_rate_limit(
            db,
            scope="email-code-daily",
            subject="global",
            max_requests=100,
            window_seconds=86_400,
            force=True,
        )


@router.get("/email-verification/status", response_model=EmailVerificationStatus, responses=ERRORS)
async def email_verification_status(
    profile: CurrentProfile, db: DatabaseSession
) -> EmailVerificationStatus:
    account = await db.get(Account, profile.id)
    return EmailVerificationStatus(
        enabled=settings.email_auth_enabled,
        verified=await account_email.verification_status(db, profile.id),
        via_google=account is not None and account.google_sub is not None,
    )


@router.post(
    "/email-verification/request",
    response_model=EmailCodeAccepted,
    status_code=202,
    responses=ERRORS,
)
async def email_verification_request(
    payload: EmailCodeRequest, profile: CurrentProfile, db: DatabaseSession, request: Request
) -> EmailCodeAccepted:
    await email_limit(db, request, payload.email, issue=True, purpose="verify")
    await account_email.request_verification(db, profile.id, payload.email)
    return EmailCodeAccepted(message="Enviamos un código a tu correo.")


@router.post("/email-verification/confirm", response_model=EmailCodeAccepted, responses=ERRORS)
async def email_verification_confirm(
    payload: EmailCodeConfirm, profile: CurrentProfile, db: DatabaseSession, request: Request
) -> EmailCodeAccepted:
    await email_limit(db, request, payload.email, issue=False, purpose="verify")
    await account_email.confirm_verification(db, profile.id, payload)
    return EmailCodeAccepted(message="Correo verificado.")


@router.post(
    "/password-reset/request",
    response_model=EmailCodeAccepted,
    status_code=202,
    responses=ERRORS,
)
async def password_reset_request(
    payload: EmailCodeRequest, db: DatabaseSession, request: Request, background: BackgroundTasks
) -> EmailCodeAccepted:
    await email_limit(db, request, payload.email, issue=True, purpose="reset")
    code = await account_email.request_reset(db, payload.email)
    if settings.auth_detailed_errors:
        return EmailCodeAccepted(message="Enviamos un código a tu correo.")
    if code is not None:
        background.add_task(account_email.deliver_reset, payload.email, code)
    return EmailCodeAccepted(
        message="Si tu cuenta admite recuperación, recibirás un código en tu correo."
    )


@router.post("/password-reset/verify", response_model=PasswordResetAuthorization, responses=ERRORS)
async def password_reset_verify(
    payload: EmailCodeConfirm, db: DatabaseSession, request: Request
) -> PasswordResetAuthorization:
    await email_limit(db, request, payload.email, issue=False, purpose="reset")
    return PasswordResetAuthorization(reset_token=await account_email.verify_reset(db, payload))


@router.post("/password-reset/confirm", response_model=EmailCodeAccepted, responses=ERRORS)
async def password_reset_confirm(
    payload: PasswordResetConfirm, db: DatabaseSession, request: Request
) -> EmailCodeAccepted:
    await email_limit(db, request, payload.email, issue=False, purpose="reset")
    await account_email.confirm_reset(db, payload)
    return EmailCodeAccepted(message="Contraseña actualizada. Inicia sesión nuevamente.")
