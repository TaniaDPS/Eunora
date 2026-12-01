from datetime import date, datetime
from typing import Annotated, Literal, Self
from uuid import UUID

from pydantic import AwareDatetime, Field, model_validator

from app.schemas.agenda import IanaZone, LocalTime
from app.schemas.mvp import ApiSchema


class PreferredStart(ApiSchema):
    agenda_item_id: UUID
    start_time: LocalTime


class HabitBlock(ApiSchema):
    habit_id: UUID
    end_time: LocalTime


class PlanningRequest(ApiSchema):
    date: date
    time_zone: IanaZone
    movable_item_ids: list[UUID] = Field(min_length=1, max_length=25)
    window_start: LocalTime
    window_end: LocalTime
    preferred_starts: list[PreferredStart] = Field(default_factory=list, max_length=25)
    habit_blocks: list[HabitBlock] = Field(default_factory=list, max_length=100)
    max_proposals: Annotated[int, Field(strict=True, ge=1, le=5)] = 3
    slot_step_minutes: Annotated[int, Field(strict=True, ge=1, le=120)] = 15

    @model_validator(mode="after")
    def consistent_request(self) -> Self:
        if self.window_end <= self.window_start:
            raise ValueError("Planning window must end after it starts on the same local date")
        ids = self.movable_item_ids
        preferred = [choice.agenda_item_id for choice in self.preferred_starts]
        habits = [block.habit_id for block in self.habit_blocks]
        if len(set(ids)) != len(ids) or len(set(preferred)) != len(preferred):
            raise ValueError("Item identifiers must be unique")
        if not set(preferred) <= set(ids) or len(set(habits)) != len(habits):
            raise ValueError(
                "Preferred starts must refer to movable items; habit IDs must be unique"
            )
        # Canonical order makes recommendation and signature independent of input order.
        self.movable_item_ids = sorted(ids)
        self.preferred_starts = sorted(self.preferred_starts, key=lambda c: c.agenda_item_id)
        self.habit_blocks = sorted(self.habit_blocks, key=lambda b: b.habit_id)
        return self


class ScheduleMove(ApiSchema):
    agenda_item_id: UUID
    scheduled_date: date
    time_zone: IanaZone
    previous_start_time: LocalTime
    previous_end_time: LocalTime
    start_time: LocalTime
    end_time: LocalTime


class ReplanProposal(ApiSchema):
    context: PlanningRequest
    moves: list[ScheduleMove] = Field(min_length=1, max_length=25)
    issued_at: AwareDatetime
    expires_at: AwareDatetime
    preview_token: str = Field(min_length=64, max_length=64, pattern=r"^[a-f0-9]{64}$")


class PlanningConflict(ApiSchema):
    first_kind: Literal["agenda_item", "habit"]
    first_id: UUID
    second_kind: Literal["agenda_item", "habit"]
    second_id: UUID
    start_time: LocalTime
    end_time: LocalTime


class ConflictRead(ApiSchema):
    date: date
    time_zone: IanaZone
    conflicts: list[PlanningConflict]
    unresolved_habit_ids: list[UUID]


class PreviewRead(ConflictRead):
    status: Literal["ready", "unavailable"]
    reason: Literal["no_available_schedule", "habit_duration_required", "fixed_conflicts"] | None
    proposals: list[ReplanProposal]


class ReplanApply(ApiSchema):
    client_application_id: UUID
    proposal: ReplanProposal


class ReplanApplicationRead(ApiSchema):
    id: UUID = Field(json_schema_extra={"readOnly": True})
    client_application_id: UUID
    applied_at: datetime = Field(json_schema_extra={"readOnly": True})
    changes: list[ScheduleMove] = Field(json_schema_extra={"readOnly": True})
