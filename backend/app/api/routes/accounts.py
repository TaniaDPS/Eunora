from typing import Annotated

from fastapi import APIRouter, Depends, Request, Response
from fastapi.security import HTTPAuthorizationCredentials

from app.api.dependencies import (
    CurrentProfile,
    DatabaseSession,
    bearer_scheme,
    get_current_profile,
)
from app.api.rate_limits import enforce_rate_limit
from app.api.responses import error_responses
from app.core.errors import AppError
from app.models.accounts import Account
from app.schemas.accounts import (
    AccountRead,
    AccountSession,
    EmailLogin,
    EmailRegistration,
    GoogleAccountSession,
    GoogleLogin,
)
from app.services import accounts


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
