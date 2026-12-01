from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query, Response
from pydantic import AwareDatetime

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.models.wellbeing import WellbeingCheckIn
from app.schemas.wellbeing import WellbeingCheckInCreate, WellbeingCheckInRead, WellbeingExport
from app.services.wellbeing import (
    delete_check_in,
    history_statement,
    owned_check_in,
    save_check_in,
)

router = APIRouter(prefix="/wellbeing-check-ins", tags=["wellbeing"])
Instant = Annotated[AwareDatetime | None, Query()]
READ_ERRORS = {**PAGINATION_RESPONSES, **error_responses(401, 422)}


@router.get("", response_model=list[WellbeingCheckInRead], responses=READ_ERRORS)
async def history(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
    since: Instant = None,
    until: Instant = None,
) -> list[WellbeingCheckIn]:
    return await paginate_collection(
        db, history_statement(profile.id, since, until), pagination, response
    )


@router.get("/export", response_model=WellbeingExport, responses=READ_ERRORS)
async def export(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
    since: Instant = None,
    until: Instant = None,
) -> WellbeingExport:
    rows = await paginate_collection(
        db, history_statement(profile.id, since, until), pagination, response
    )
    return WellbeingExport(check_ins=[WellbeingCheckInRead.model_validate(row) for row in rows])


@router.put(
    "/{check_in_id}",
    response_model=WellbeingCheckInRead,
    status_code=201,
    dependencies=[profile_limit("wellbeing-write", 120)],
    responses=error_responses(401, 403, 404, 409, 422, 429, 503),
)
async def create(
    check_in_id: UUID,
    payload: WellbeingCheckInCreate,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> WellbeingCheckIn:
    return await save_check_in(db, profile.id, check_in_id, payload)


@router.get(
    "/{check_in_id}", response_model=WellbeingCheckInRead, responses=error_responses(401, 404, 422)
)
async def detail(
    check_in_id: UUID, profile: CurrentProfile, db: DatabaseSession
) -> WellbeingCheckIn:
    return await owned_check_in(db, profile.id, check_in_id)


@router.delete(
    "/{check_in_id}",
    status_code=204,
    dependencies=[profile_limit("wellbeing-write", 120)],
    responses=error_responses(401, 404, 422, 429, 503),
)
async def remove(check_in_id: UUID, profile: CurrentProfile, db: DatabaseSession) -> Response:
    await delete_check_in(db, profile.id, check_in_id)
    return Response(status_code=204)
