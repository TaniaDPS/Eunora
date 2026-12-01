from typing import Annotated, Literal
from uuid import UUID

from pydantic import AwareDatetime, Field, field_validator, model_validator

from app.domain.exercises import EXERCISE_IDS
from app.schemas.mvp import ApiSchema


class ExerciseExecutionStart(ApiSchema):
    exercise_id: str = Field(min_length=1, max_length=30)
    started_at: AwareDatetime
    intervention_id: UUID | None = None
    focus_session_id: UUID | None = None

    @field_validator("exercise_id")
    @classmethod
    def known_exercise(cls, value: str) -> str:
        if value not in EXERCISE_IDS:
            raise ValueError("Unknown exercise")
        return value


class ExerciseResult(ApiSchema):
    perceived_helpfulness: Annotated[int, Field(strict=True, ge=1, le=5)]


class ExerciseExecutionFinish(ApiSchema):
    client_finish_id: UUID
    status: Literal["completed", "abandoned"]
    ended_at: AwareDatetime
    effective_seconds: Annotated[int, Field(strict=True, ge=0, le=86400)] | None
    result: ExerciseResult | None = None

    @model_validator(mode="after")
    def completed_duration(self) -> "ExerciseExecutionFinish":
        if self.status == "completed" and self.effective_seconds is None:
            raise ValueError("Completed executions require an observed duration")
        return self


class ExerciseExecutionRead(ExerciseExecutionStart):
    id: UUID
    status: Literal["active", "completed", "abandoned"]
    client_finish_id: UUID | None
    ended_at: AwareDatetime | None
    effective_seconds: int | None
    result: ExerciseResult | None
