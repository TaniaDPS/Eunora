from uuid import UUID

from fastapi import APIRouter, Depends, Response
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.preconditions import require_unchanged
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.models import PersonalMessage
from app.schemas.personal_messages import (
    PersonalMessageCreate,
    PersonalMessagePatch,
    PersonalMessageRead,
)
from app.services import personal_messages

router = APIRouter(
    dependencies=[Depends(require_unchanged)],
    prefix="/personal-messages",
    tags=["personal messages"],
)
WRITE_ERRORS = error_responses(401, 404, 409, 422, 429, 503)


@router.post(
    "",
    response_model=PersonalMessageRead,
    status_code=201,
    dependencies=[profile_limit("personal-message-write", 120)],
    responses=error_responses(401, 404, 409, 422, 429, 503),
)
async def create(
    payload: PersonalMessageCreate, profile: CurrentProfile, db: DatabaseSession
) -> PersonalMessage:
    return await personal_messages.create_message(db, profile.id, payload)


@router.get(
    "",
    response_model=list[PersonalMessageRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 422)},
)
async def list_messages(
    profile: CurrentProfile, db: DatabaseSession, pagination: Pagination, response: Response
) -> list[PersonalMessage]:
    return await paginate_collection(
        db,
        select(PersonalMessage)
        .where(PersonalMessage.profile_id == profile.id)
        .order_by(PersonalMessage.created_at.desc(), PersonalMessage.id.desc()),
        pagination,
        response,
    )


@router.get(
    "/{message_id}", response_model=PersonalMessageRead, responses=error_responses(401, 404, 422)
)
async def detail(message_id: UUID, profile: CurrentProfile, db: DatabaseSession) -> PersonalMessage:
    return await personal_messages.owned_message(db, profile.id, message_id)


@router.patch(
    "/{message_id}",
    response_model=PersonalMessageRead,
    dependencies=[profile_limit("personal-message-write", 120)],
    responses=WRITE_ERRORS,
)
async def patch(
    message_id: UUID, payload: PersonalMessagePatch, profile: CurrentProfile, db: DatabaseSession
) -> PersonalMessage:
    return await personal_messages.update_message(db, profile.id, message_id, payload)


@router.delete(
    "/{message_id}",
    status_code=204,
    response_class=Response,
    dependencies=[profile_limit("personal-message-write", 120)],
    responses=WRITE_ERRORS,
)
async def delete(message_id: UUID, profile: CurrentProfile, db: DatabaseSession) -> Response:
    await personal_messages.delete_message(db, profile.id, message_id)
    return Response(status_code=204)
