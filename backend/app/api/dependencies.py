from typing import Annotated

from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AuthenticationError
from app.core.security import hash_session_token
from app.db.session import get_db
from app.models import AnonymousProfile, AnonymousSession

bearer_scheme = HTTPBearer(auto_error=False)
DatabaseSession = Annotated[AsyncSession, Depends(get_db)]


async def get_current_profile(
    db: DatabaseSession,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer_scheme)],
) -> AnonymousProfile:
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise AuthenticationError()

    token_hash = hash_session_token(credentials.credentials)
    profile = await db.scalar(
        select(AnonymousProfile)
        .join(AnonymousSession)
        .where(
            AnonymousSession.token_hash == token_hash,
            AnonymousSession.revoked_at.is_(None),
        )
    )
    if profile is None:
        raise AuthenticationError()
    return profile


CurrentProfile = Annotated[AnonymousProfile, Depends(get_current_profile)]


async def get_current_session(
    db: DatabaseSession,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer_scheme)],
) -> AnonymousSession:
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise AuthenticationError()

    session = await db.scalar(
        select(AnonymousSession)
        .join(AnonymousProfile)
        .where(
            AnonymousSession.token_hash == hash_session_token(credentials.credentials),
            AnonymousSession.revoked_at.is_(None),
        )
    )
    if session is None:
        raise AuthenticationError()
    return session


CurrentAnonymousSession = Annotated[AnonymousSession, Depends(get_current_session)]
