from fastapi import APIRouter, Response, status
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.core.errors import NotFoundError
from app.models import GuidingIntention
from app.schemas.mvp import GuidingIntentionCreate, GuidingIntentionRead
from app.services.guiding_intentions import activate_guiding_intention

router = APIRouter(prefix="/guiding-intentions")


@router.post(
    "",
    response_model=GuidingIntentionRead,
    status_code=status.HTTP_201_CREATED,
    dependencies=[profile_limit("guiding-intention-write", 60)],
    responses={
        200: {"model": GuidingIntentionRead, "description": "Identical idempotent replay"},
        **error_responses(401, 404, 409, 422, 429, 503),
    },
)
async def activate(
    payload: GuidingIntentionCreate,
    profile: CurrentProfile,
    db: DatabaseSession,
    response: Response,
) -> GuidingIntention:
    result = await activate_guiding_intention(db, profile.id, payload)
    if result.replayed:
        response.status_code = status.HTTP_200_OK
    return result.intention


@router.get("/current", response_model=GuidingIntentionRead, responses=error_responses(401, 404))
async def get_current(profile: CurrentProfile, db: DatabaseSession) -> GuidingIntention:
    intention = await db.scalar(
        select(GuidingIntention).where(
            GuidingIntention.profile_id == profile.id, GuidingIntention.ended_at.is_(None)
        )
    )
    if intention is None:
        raise NotFoundError("Guiding intention")
    return intention


@router.get(
    "",
    response_model=list[GuidingIntentionRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 422)},
)
async def list_history(
    profile: CurrentProfile, db: DatabaseSession, pagination: Pagination, response: Response
) -> list[GuidingIntention]:
    return await paginate_collection(
        db,
        select(GuidingIntention)
        .where(GuidingIntention.profile_id == profile.id)
        .order_by(GuidingIntention.started_at.desc(), GuidingIntention.id.desc()),
        pagination,
        response,
    )
