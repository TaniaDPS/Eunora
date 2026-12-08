from uuid import UUID

from fastapi import APIRouter, Depends, Request, Response
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.preconditions import require_active_content_session, require_unchanged
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.domain.goals import GoalFilter
from app.models import Goal, GoalTask
from app.schemas.goals import GoalCreate, GoalPatch, GoalRead, TaskCreate, TaskPatch, TaskRead
from app.services import goals

router = APIRouter(
    dependencies=[Depends(require_active_content_session), Depends(require_unchanged)],
    prefix="/goals",
    tags=["goals"],
)
WRITE_ERRORS = error_responses(401, 404, 409, 422, 429, 503)
CONTENT_WRITE_ERRORS = {**WRITE_ERRORS, **error_responses(403)}


@router.post(
    "",
    response_model=GoalRead,
    status_code=201,
    dependencies=[profile_limit("goal-write", 120)],
    responses={
        200: {"model": GoalRead, "description": "Identical creation replay"},
        **CONTENT_WRITE_ERRORS,
    },
)
async def create(
    payload: GoalCreate, profile: CurrentProfile, db: DatabaseSession, response: Response
) -> GoalRead:
    goal, replayed = await goals.create_goal(db, profile.id, payload)
    if replayed:
        response.status_code = 200
    return (await goals.goal_reads(db, profile.id, [goal]))[0]


@router.get(
    "",
    response_model=list[GoalRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 422)},
)
async def list_goals(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
    state: GoalFilter = GoalFilter.ALL,
) -> list[GoalRead]:
    query = select(Goal).where(Goal.profile_id == profile.id, Goal.archived_at.is_(None))
    if state == GoalFilter.ACTIVE:
        query = query.where(Goal.completed_at.is_(None))
    elif state == GoalFilter.COMPLETED:
        query = query.where(Goal.completed_at.is_not(None))
    items = await paginate_collection(
        db, query.order_by(Goal.created_at.desc(), Goal.id.desc()), pagination, response
    )
    return await goals.goal_reads(db, profile.id, items)


@router.get("/{goal_id}", response_model=GoalRead, responses=error_responses(401, 404, 422))
async def get_goal(goal_id: UUID, profile: CurrentProfile, db: DatabaseSession) -> GoalRead:
    goal = await goals.owned_goal(db, profile.id, goal_id)
    return (await goals.goal_reads(db, profile.id, [goal]))[0]


@router.patch(
    "/{goal_id}",
    response_model=GoalRead,
    dependencies=[profile_limit("goal-write", 120)],
    responses=CONTENT_WRITE_ERRORS,
)
async def patch_goal(
    goal_id: UUID,
    payload: GoalPatch,
    profile: CurrentProfile,
    db: DatabaseSession,
    request: Request,
) -> GoalRead:
    goal = await goals.update_goal(
        db, profile.id, goal_id, payload, has_if_match="if-match" in request.headers
    )
    return (await goals.goal_reads(db, profile.id, [goal]))[0]


@router.delete(
    "/{goal_id}",
    status_code=204,
    response_class=Response,
    dependencies=[profile_limit("goal-write", 120)],
    responses=WRITE_ERRORS,
)
async def archive(goal_id: UUID, profile: CurrentProfile, db: DatabaseSession) -> Response:
    await goals.archive_goal(db, profile.id, goal_id)
    return Response(status_code=204)


@router.post(
    "/{goal_id}/tasks",
    response_model=TaskRead,
    status_code=201,
    dependencies=[profile_limit("goal-task-write", 240)],
    responses={
        200: {"model": TaskRead, "description": "Identical creation replay"},
        **CONTENT_WRITE_ERRORS,
    },
)
async def create_task(
    goal_id: UUID,
    payload: TaskCreate,
    profile: CurrentProfile,
    db: DatabaseSession,
    response: Response,
) -> GoalTask:
    task, replayed = await goals.create_task(db, profile.id, goal_id, payload)
    if replayed:
        response.status_code = 200
    return task


@router.get(
    "/{goal_id}/tasks",
    response_model=list[TaskRead],
    responses={**PAGINATION_RESPONSES, **error_responses(401, 404, 422)},
)
async def list_tasks(
    goal_id: UUID,
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
) -> list[GoalTask]:
    await goals.owned_goal(db, profile.id, goal_id)
    return await paginate_collection(
        db,
        select(GoalTask)
        .where(
            GoalTask.profile_id == profile.id,
            GoalTask.goal_id == goal_id,
            GoalTask.archived_at.is_(None),
        )
        .order_by(GoalTask.position, GoalTask.created_at, GoalTask.id),
        pagination,
        response,
    )


@router.get(
    "/{goal_id}/tasks/{task_id}", response_model=TaskRead, responses=error_responses(401, 404, 422)
)
async def get_task(
    goal_id: UUID, task_id: UUID, profile: CurrentProfile, db: DatabaseSession
) -> GoalTask:
    _, task = await goals.owned_task(db, profile.id, goal_id, task_id)
    return task


@router.patch(
    "/{goal_id}/tasks/{task_id}",
    response_model=TaskRead,
    dependencies=[profile_limit("goal-task-write", 240)],
    responses=CONTENT_WRITE_ERRORS,
)
async def patch_task(
    goal_id: UUID,
    task_id: UUID,
    payload: TaskPatch,
    profile: CurrentProfile,
    db: DatabaseSession,
    request: Request,
) -> GoalTask:
    return await goals.update_task(
        db, profile.id, goal_id, task_id, payload, has_if_match="if-match" in request.headers
    )


@router.delete(
    "/{goal_id}/tasks/{task_id}",
    status_code=204,
    response_class=Response,
    dependencies=[profile_limit("goal-task-write", 240)],
    responses=WRITE_ERRORS,
)
async def archive_task(
    goal_id: UUID, task_id: UUID, profile: CurrentProfile, db: DatabaseSession
) -> Response:
    await goals.archive_task(db, profile.id, goal_id, task_id)
    return Response(status_code=204)
