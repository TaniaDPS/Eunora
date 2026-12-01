from uuid import UUID

from fastapi import APIRouter, Response, status
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.responses import error_responses
from app.models import Intention
from app.schemas.mvp import IntentionCreate, IntentionRead, IntentionUpdate
from app.services.intentions import get_owned_intention, update_owned_intention

router = APIRouter(prefix="/intentions")


@router.post(
    "",
    response_model=IntentionRead,
    status_code=status.HTTP_201_CREATED,
    responses=error_responses(401, 422),
)
async def create_intention(
    payload: IntentionCreate, profile: CurrentProfile, db: DatabaseSession
) -> Intention:
    intention = Intention(profile_id=profile.id, **payload.model_dump())
    db.add(intention)
    await db.commit()
    await db.refresh(intention)
    return intention


@router.get(
    "",
    response_model=list[IntentionRead],
    responses={
        **PAGINATION_RESPONSES,
        **error_responses(401, 422),
    },
)
async def list_intentions(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
) -> list[Intention]:
    return await paginate_collection(
        db,
        select(Intention)
        .where(Intention.profile_id == profile.id)
        .order_by(Intention.starts_at.desc(), Intention.id.desc()),
        pagination,
        response,
    )


@router.get(
    "/{intention_id}",
    response_model=IntentionRead,
    responses=error_responses(401, 404, 422),
)
async def get_intention(
    intention_id: UUID, profile: CurrentProfile, db: DatabaseSession
) -> Intention:
    return await get_owned_intention(db, profile.id, intention_id)


@router.patch(
    "/{intention_id}",
    response_model=IntentionRead,
    responses=error_responses(401, 404, 422),
)
async def update_intention(
    intention_id: UUID,
    payload: IntentionUpdate,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> Intention:
    return await update_owned_intention(db, profile.id, intention_id, payload)
