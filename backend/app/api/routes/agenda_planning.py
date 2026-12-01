from datetime import date
from typing import Annotated

from fastapi import APIRouter, Query, Response

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.schemas.agenda import IanaZone
from app.schemas.agenda_planning import (
    ConflictRead,
    PlanningRequest,
    PreviewRead,
    ReplanApplicationRead,
    ReplanApply,
)
from app.services import agenda_planning

router = APIRouter(prefix="/agenda", tags=["agenda planning"])
PLAN_ERRORS = error_responses(401, 404, 409, 422, 429, 503)


@router.get(
    "/conflicts",
    response_model=ConflictRead,
    dependencies=[profile_limit("agenda-plan", 120)],
    responses=PLAN_ERRORS,
)
async def conflicts(
    local_date: Annotated[date, Query(alias="date")],
    time_zone: IanaZone,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> ConflictRead:
    return await agenda_planning.detect_conflicts(db, profile.id, local_date, time_zone)


@router.post(
    "/replanning/preview",
    response_model=PreviewRead,
    dependencies=[profile_limit("agenda-plan", 120)],
    responses=PLAN_ERRORS,
)
async def preview(
    payload: PlanningRequest, profile: CurrentProfile, db: DatabaseSession
) -> PreviewRead:
    return await agenda_planning.preview(db, profile.id, payload)


@router.post(
    "/replanning/apply",
    response_model=ReplanApplicationRead,
    status_code=201,
    dependencies=[profile_limit("agenda-write", 240)],
    responses={
        200: {"model": ReplanApplicationRead, "description": "Identical application replay"},
        **PLAN_ERRORS,
    },
)
async def apply(
    payload: ReplanApply, profile: CurrentProfile, db: DatabaseSession, response: Response
) -> ReplanApplicationRead:
    receipt, replayed = await agenda_planning.apply(db, profile.id, payload)
    if replayed:
        response.status_code = 200
    return ReplanApplicationRead.model_validate(receipt)
