from datetime import date, datetime, time
from typing import Annotated, Self
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import Field, field_validator, model_validator
from pydantic.json_schema import SkipJsonSchema

from app.domain.habits import HabitFrequency, HabitLabelKind
from app.domain.synced_content import ContentCategory
from app.schemas.local_labels import LabelKey, LocalLabelConfig
from app.schemas.mvp import ApiSchema
from app.schemas.synced_titles import CategoryBackfill, ContentPatch, SyncedTitle

type IsoWeekday = Annotated[int, Field(strict=True, ge=1, le=7)]
type WeeklyCount = Annotated[int, Field(strict=True, ge=1, le=7)]
type IanaZoneString = Annotated[str, Field(min_length=1, max_length=64)]


class HabitConfig(LocalLabelConfig):
    goal_id: UUID | None = None
    frequency_type: HabitFrequency
    days_of_week: list[IsoWeekday] | None = Field(default=None, max_length=7)
    times_per_week: WeeklyCount | None = None
    scheduled_time: time | None = None
    time_zone: IanaZoneString
    is_active: bool = True

    @field_validator("scheduled_time")
    @classmethod
    def local_time(cls, value: time | None) -> time | None:
        if value is not None and value.tzinfo is not None:
            raise ValueError("scheduled_time must be a local time without offset")
        return value

    @field_validator("time_zone")
    @classmethod
    def iana_zone(cls, value: str) -> str:
        try:
            ZoneInfo(value)
        except (ZoneInfoNotFoundError, ValueError) as exc:
            raise ValueError("time_zone must be a valid IANA zone") from exc
        return value

    @model_validator(mode="after")
    def consistent_config(self) -> Self:
        if self.frequency_type == HabitFrequency.SPECIFIC_DAYS:
            if not self.days_of_week or len(set(self.days_of_week)) != len(self.days_of_week):
                raise ValueError("specific_days requires unique ISO weekdays")
            self.days_of_week = sorted(self.days_of_week)
        elif self.days_of_week is not None:
            raise ValueError("days_of_week is only valid with specific_days")
        if (self.frequency_type == HabitFrequency.TIMES_PER_WEEK) != (
            self.times_per_week is not None
        ):
            raise ValueError("times_per_week is required only with times_per_week frequency")
        return self


class HabitCreate(HabitConfig):
    client_habit_id: UUID
    title: SyncedTitle | None = None
    category: ContentCategory | None = None


class HabitPatch(ContentPatch[CategoryBackfill]):
    category: ContentCategory | None = None
    goal_id: UUID | None = None
    label_kind: HabitLabelKind | SkipJsonSchema[None] = None
    label_key: LabelKey | None = None
    frequency_type: HabitFrequency | SkipJsonSchema[None] = None
    days_of_week: list[IsoWeekday] | None = Field(default=None, max_length=7)
    times_per_week: WeeklyCount | None = None
    scheduled_time: time | None = None
    time_zone: IanaZoneString | SkipJsonSchema[None] = None
    is_active: bool | SkipJsonSchema[None] = None


class HabitRead(HabitConfig):
    id: UUID
    client_habit_id: UUID
    title: SyncedTitle | None = None
    category: ContentCategory | None = None
    cleared_content_fields: list[str] = Field(
        default_factory=list, json_schema_extra={"readOnly": True}
    )
    archived_at: datetime | None
    created_at: datetime
    updated_at: datetime


class HabitCompletionCreate(ApiSchema):
    client_completion_id: UUID
    completed_on: date


class HabitCompletionRead(ApiSchema):
    id: UUID
    client_completion_id: UUID
    habit_id: UUID
    completed_on: date
    recorded_at: datetime


class DailyHabit(HabitRead):
    completed_on_date: bool
    completed_this_week: int
    target_this_week: int


class HabitDailySummary(ApiSchema):
    date: date
    total_habits: int
    completed_habits: int
    completion_percentage: int
    scheduled_habits: list[DailyHabit]
    flexible_habits: list[DailyHabit]
