from fastapi import APIRouter

from app.api.dependencies import CurrentProfile
from app.api.responses import error_responses
from app.domain.exercises import EXERCISES
from app.schemas.mvp import ExerciseRead

router = APIRouter(prefix="/exercises")


@router.get(
    "",
    response_model=list[ExerciseRead],
    responses=error_responses(401),
)
async def list_exercises(_: CurrentProfile) -> list[ExerciseRead]:
    return EXERCISES
