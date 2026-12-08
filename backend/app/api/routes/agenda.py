from datetime import UTC, date, datetime
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Query, Request, Response

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.preconditions import require_active_content_session, require_unchanged
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.models import AgendaItem
from app.schemas.agenda import (
    AgendaCreate,
    AgendaDay,
    AgendaPatch,
    AgendaRange,
    AgendaRead,
    AgendaReplacement,
    SourceKind,
)
from app.services import agenda

router = APIRouter(
    dependencies=[Depends(require_active_content_session), Depends(require_unchanged)],
    prefix="/agenda",
    tags=["agenda"],
)
WRITE_ERRORS = error_responses(401, 404, 409, 422, 429, 503)
CONTENT_WRITE_ERRORS = {**WRITE_ERRORS, **error_responses(403)}


@router.post(
    "/items",
    response_model=AgendaRead,
    status_code=201,
    dependencies=[profile_limit("agenda-write", 240)],
    responses={
        200: {"model": AgendaRead, "description": "Identical creation replay"},
        **CONTENT_WRITE_ERRORS,
    },
)
async def create(
    payload: AgendaCreate, profile: CurrentProfile, db: DatabaseSession, response: Response
) -> AgendaRead:
    item, replayed = await agenda.create_item(db, profile.id, payload)
    if replayed:
        response.status_code = 200
    return agenda.item_read(item)


@router.get(
    "/items",
    response_model=list[AgendaRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 422)},
)
async def list_items(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
    local_date: Annotated[date | None, Query(alias="date")] = None,
    scheduled: bool | None = None,
    completed: bool | None = None,
    source_kind: SourceKind | None = None,
) -> list[AgendaRead]:
    query = agenda.items_query(profile.id)
    if local_date is not None:
        query = query.where(AgendaItem.scheduled_date == local_date)
    if scheduled is not None:
        query = query.where(
            AgendaItem.start_time.is_not(None) if scheduled else AgendaItem.start_time.is_(None)
        )
    if completed is not None:
        expr = agenda.completed_expression()
        query = query.where(expr.is_not(None) if completed else expr.is_(None))
    if source_kind is not None:
        query = query.where(AgendaItem.source_kind == source_kind)
    items = await paginate_collection(db, agenda.ordered_items(query), pagination, response)
    return [agenda.item_read(item) for item in items]


@router.get(
    "/items/{agenda_item_id}", response_model=AgendaRead, responses=error_responses(401, 404, 422)
)
async def detail(agenda_item_id: UUID, profile: CurrentProfile, db: DatabaseSession) -> AgendaRead:
    return agenda.item_read(await agenda.owned_item(db, profile.id, agenda_item_id))


@router.patch(
    "/items/{agenda_item_id}",
    response_model=AgendaRead,
    dependencies=[profile_limit("agenda-write", 240)],
    responses=CONTENT_WRITE_ERRORS,
)
async def patch(
    agenda_item_id: UUID,
    payload: AgendaPatch,
    profile: CurrentProfile,
    db: DatabaseSession,
    request: Request,
) -> AgendaRead:
    item = await agenda.update_item(
        db, profile.id, agenda_item_id, payload, has_if_match="if-match" in request.headers
    )
    return agenda.item_read(item)


@router.post(
    "/items/{agenda_item_id}/replace",
    response_model=AgendaRead,
    status_code=201,
    dependencies=[profile_limit("agenda-write", 240)],
    responses={
        200: {"model": AgendaRead, "description": "Identical replacement replay"},
        **CONTENT_WRITE_ERRORS,
    },
)
async def replace(
    agenda_item_id: UUID,
    payload: AgendaReplacement,
    profile: CurrentProfile,
    db: DatabaseSession,
    response: Response,
) -> AgendaRead:
    item, replayed = await agenda.replace_task_planning(db, profile.id, agenda_item_id, payload)
    if replayed:
        response.status_code = 200
    return agenda.item_read(item)


@router.delete(
    "/items/{agenda_item_id}",
    status_code=204,
    response_class=Response,
    dependencies=[profile_limit("agenda-write", 240)],
    responses=WRITE_ERRORS,
)
async def archive(agenda_item_id: UUID, profile: CurrentProfile, db: DatabaseSession) -> Response:
    await agenda.archive_item(db, profile.id, agenda_item_id)
    return Response(status_code=204)


@router.get("/day", response_model=AgendaDay, responses=error_responses(401, 422))
async def day(
    local_date: Annotated[date, Query(alias="date")],
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
) -> AgendaDay:
    return (await agenda.calendar_days(db, profile.id, local_date, local_date, pagination))[0]


@router.get("/range", response_model=AgendaRange, responses=error_responses(401, 422))
async def calendar_range(
    from_date: Annotated[date, Query(alias="from", description="Inclusive local start date")],
    to_date: Annotated[date, Query(alias="to", description="Inclusive end; maximum 31 dates")],
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
) -> AgendaRange:
    days = await agenda.calendar_days(db, profile.id, from_date, to_date, pagination)
    return AgendaRange(from_date=from_date, to_date=to_date, days=days)


@router.get("/unscheduled", response_model=AgendaDay, responses=error_responses(401, 422))
async def unscheduled(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    local_date: Annotated[
        date | None,
        Query(
            alias="date",
            description="Local date for activities/habits; defaults to current UTC date",
        ),
    ] = None,
) -> AgendaDay:
    selected = local_date or datetime.now(UTC).date()
    return (
        await agenda.calendar_days(
            db, profile.id, selected, selected, pagination, only_unscheduled=True
        )
    )[0]
