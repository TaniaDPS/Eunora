from datetime import date
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Query, Request, Response, status
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.preconditions import require_active_content_session, require_unchanged
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.domain.habits import HabitFilter
from app.models import Habit, HabitCompletion
from app.schemas.habits import (
    HabitCompletionCreate,
    HabitCompletionRead,
    HabitCreate,
    HabitDailySummary,
    HabitPatch,
    HabitRead,
)
from app.services import habits

router = APIRouter(
    dependencies=[Depends(require_active_content_session), Depends(require_unchanged)],
    prefix="/habits",
    tags=["habits"],
)
WRITE_ERRORS = error_responses(401, 404, 409, 422, 429, 503)
CONTENT_WRITE_ERRORS = {**WRITE_ERRORS, **error_responses(403)}


@router.post(
    "",
    response_model=HabitRead,
    status_code=201,
    dependencies=[profile_limit("habit-write", 120)],
    responses={
        200: {"model": HabitRead, "description": "Identical creation replay"},
        **CONTENT_WRITE_ERRORS,
    },
)
async def create(
    payload: HabitCreate, profile: CurrentProfile, db: DatabaseSession, response: Response
) -> Habit:
    habit, replayed = await habits.create_habit(db, profile.id, payload)
    if replayed:
        response.status_code = 200
    return habit


@router.get(
    "",
    response_model=list[HabitRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 422)},
)
async def list_habits(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
    state: HabitFilter = HabitFilter.ALL,
) -> list[Habit]:
    query = select(Habit).where(Habit.profile_id == profile.id, Habit.archived_at.is_(None))
    if state != HabitFilter.ALL:
        query = query.where(Habit.is_active.is_(state == HabitFilter.ACTIVE))
    return await paginate_collection(
        db, query.order_by(Habit.created_at.desc(), Habit.id.desc()), pagination, response
    )


# Static route must precede the UUID detail route.
@router.get("/daily-summary", response_model=HabitDailySummary, responses=error_responses(401, 422))
async def get_daily_summary(
    profile: CurrentProfile, db: DatabaseSession, local_date: Annotated[date, Query(alias="date")]
) -> HabitDailySummary:
    return await habits.daily_summary(db, profile.id, local_date)


@router.get("/{habit_id}", response_model=HabitRead, responses=error_responses(401, 404, 422))
async def get_habit(habit_id: UUID, profile: CurrentProfile, db: DatabaseSession) -> Habit:
    return await habits.owned_habit(db, profile.id, habit_id)


@router.patch(
    "/{habit_id}",
    response_model=HabitRead,
    dependencies=[profile_limit("habit-write", 120)],
    responses=CONTENT_WRITE_ERRORS,
)
async def patch_habit(
    habit_id: UUID,
    payload: HabitPatch,
    profile: CurrentProfile,
    db: DatabaseSession,
    request: Request,
) -> Habit:
    return await habits.update_habit(
        db, profile.id, habit_id, payload, has_if_match="if-match" in request.headers
    )


@router.delete(
    "/{habit_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    response_class=Response,
    dependencies=[profile_limit("habit-write", 120)],
    responses=WRITE_ERRORS,
)
async def archive(habit_id: UUID, profile: CurrentProfile, db: DatabaseSession) -> Response:
    await habits.archive_habit(db, profile.id, habit_id)
    return Response(status_code=204)


@router.post(
    "/{habit_id}/completions",
    response_model=HabitCompletionRead,
    status_code=201,
    dependencies=[profile_limit("habit-completion-write", 240)],
    responses={
        200: {"model": HabitCompletionRead, "description": "Identical replay"},
        **WRITE_ERRORS,
    },
)
async def complete(
    habit_id: UUID,
    payload: HabitCompletionCreate,
    profile: CurrentProfile,
    db: DatabaseSession,
    response: Response,
) -> HabitCompletion:
    completion, replayed = await habits.complete_habit(db, profile.id, habit_id, payload)
    if replayed:
        response.status_code = 200
    return completion


@router.delete(
    "/{habit_id}/completions/{completed_on}",
    status_code=204,
    response_class=Response,
    dependencies=[profile_limit("habit-completion-write", 240)],
    responses=WRITE_ERRORS,
)
async def uncomplete(
    habit_id: UUID, completed_on: date, profile: CurrentProfile, db: DatabaseSession
) -> Response:
    await habits.uncomplete_habit(db, profile.id, habit_id, completed_on)
    return Response(status_code=204)


@router.get(
    "/{habit_id}/completions",
    response_model=list[HabitCompletionRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 404, 422)},
)
async def completion_history(
    habit_id: UUID,
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
    from_date: Annotated[date | None, Query(alias="from")] = None,
    to_date: Annotated[date | None, Query(alias="to")] = None,
) -> list[HabitCompletion]:
    habit = await habits.owned_habit(db, profile.id, habit_id)
    start, end = habits.completion_range(habit, from_date, to_date)
    return await paginate_collection(
        db,
        select(HabitCompletion)
        .where(
            HabitCompletion.profile_id == profile.id,
            HabitCompletion.habit_id == habit_id,
            HabitCompletion.completed_on >= start,
            HabitCompletion.completed_on <= end,
        )
        .order_by(HabitCompletion.completed_on.desc(), HabitCompletion.id.desc()),
        pagination,
        response,
    )
