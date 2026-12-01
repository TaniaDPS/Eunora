from fastapi import APIRouter, Depends, Response, status

from app.api.dependencies import CurrentAnonymousSession, CurrentProfile, DatabaseSession
from app.api.rate_limits import (
    limit_anonymous_session,
    limit_session_rotation,
)
from app.api.responses import error_responses
from app.schemas.mvp import (
    AnonymousSessionCreate,
    AnonymousSessionCreated,
    ProfileRead,
)
from app.schemas.sessions import AnonymousSessionRotate, AnonymousSessionRotated
from app.services.sessions import (
    create_anonymous_session,
    revoke_anonymous_session,
    rotate_anonymous_session,
)

router = APIRouter(prefix="/sessions")


@router.post(
    "/anonymous",
    response_model=AnonymousSessionCreated,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(limit_anonymous_session)],
    responses={
        200: {
            "model": AnonymousSessionCreated,
            "description": "Idempotent replay of an existing anonymous session",
        },
        **error_responses(409, 422, 429, 503),
    },
)
async def create_session(
    payload: AnonymousSessionCreate,
    db: DatabaseSession,
    response: Response,
) -> AnonymousSessionCreated:
    created = await create_anonymous_session(
        db,
        payload.privacy_notice_version,
        payload.client_session_token,
    )

    if created.replayed:
        response.status_code = status.HTTP_200_OK

    return AnonymousSessionCreated(
        profile_id=created.profile.id,
        session_token=created.token,
        token_type="Bearer",
        created_at=created.profile.created_at,
        recovery_limitation=(
            "The profile can be recovered using the securely stored session token. "
            "Loss of the token without another recovery mechanism prevents access."
        ),
    )


@router.get(
    "/me",
    response_model=ProfileRead,
    responses=error_responses(401),
)
async def recover_session(profile: CurrentProfile) -> ProfileRead:
    return ProfileRead.model_validate(profile)


@router.post(
    "/me/rotate",
    response_model=AnonymousSessionRotated,
    dependencies=[Depends(limit_session_rotation)],
    responses=error_responses(401, 409, 422, 429, 503),
)
async def rotate_session(
    payload: AnonymousSessionRotate,
    session: CurrentAnonymousSession,
    db: DatabaseSession,
) -> AnonymousSessionRotated:
    rotated = await rotate_anonymous_session(
        db,
        session,
        payload.new_session_token,
    )

    return AnonymousSessionRotated(
        profile_id=rotated.profile_id,
        session_token=rotated.token,
        token_type="Bearer",
        created_at=rotated.created_at,
    )


@router.delete(
    "/me",
    status_code=status.HTTP_204_NO_CONTENT,
    response_class=Response,
    responses=error_responses(401),
)
async def revoke_session(session: CurrentAnonymousSession, db: DatabaseSession) -> Response:
    await revoke_anonymous_session(db, session)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
