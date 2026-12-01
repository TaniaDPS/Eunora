from uuid import UUID

from fastapi import APIRouter, Response
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.models.exercise_executions import ExerciseExecution
from app.schemas.exercise_executions import (
    ExerciseExecutionFinish,
    ExerciseExecutionRead,
    ExerciseExecutionStart,
)
from app.services.exercise_executions import finish_execution, owned_execution, start_execution

router = APIRouter(prefix="/exercise-executions", tags=["exercises"])
WRITE_ERRORS = error_responses(401, 404, 409, 422, 429, 503)


@router.put(
    "/{execution_id}",
    response_model=ExerciseExecutionRead,
    status_code=201,
    dependencies=[profile_limit("exercise-write", 120)],
    responses=WRITE_ERRORS,
)
async def start(
    execution_id: UUID,
    payload: ExerciseExecutionStart,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> ExerciseExecution:
    return await start_execution(db, profile.id, execution_id, payload)


@router.patch(
    "/{execution_id}/finish",
    response_model=ExerciseExecutionRead,
    dependencies=[profile_limit("exercise-write", 120)],
    responses=WRITE_ERRORS,
)
async def finish(
    execution_id: UUID,
    payload: ExerciseExecutionFinish,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> ExerciseExecution:
    return await finish_execution(db, profile.id, execution_id, payload)


@router.get(
    "/{execution_id}",
    response_model=ExerciseExecutionRead,
    responses=error_responses(401, 404, 422),
)
async def detail(
    execution_id: UUID, profile: CurrentProfile, db: DatabaseSession
) -> ExerciseExecution:
    return await owned_execution(db, profile.id, execution_id)


@router.get(
    "",
    response_model=list[ExerciseExecutionRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 422)},
)
async def history(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
) -> list[ExerciseExecution]:
    return await paginate_collection(
        db,
        select(ExerciseExecution)
        .where(ExerciseExecution.profile_id == profile.id)
        .order_by(ExerciseExecution.started_at.desc(), ExerciseExecution.id.desc()),
        pagination,
        response,
    )
