from fastapi import APIRouter

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.responses import error_responses
from app.schemas.support import SupportContextQuery, SupportContextRead
from app.services.support import context_support

router = APIRouter(prefix="/support", tags=["context support"])


@router.post(
    "/context", response_model=SupportContextRead, responses=error_responses(401, 404, 409, 422)
)
async def context(
    payload: SupportContextQuery, profile: CurrentProfile, db: DatabaseSession
) -> SupportContextRead:
    return await context_support(db, profile.id, payload)
