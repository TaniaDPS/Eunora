from datetime import UTC, date, datetime, time
from typing import Annotated, Literal, Self
from uuid import UUID
from zoneinfo import ZoneInfo

from pydantic import AfterValidator, AwareDatetime, Field, StrictBool, model_validator
from pydantic.json_schema import SkipJsonSchema

from app.domain.habits import HabitLabelKind
from app.domain.synced_content import ContentCategory
from app.schemas.goals import TaskPosition, TaskRead
from app.schemas.habits import DailyHabit, HabitConfig, IanaZoneString
from app.schemas.local_labels import LabelKey, LocalLabelConfig
from app.schemas.mvp import ApiSchema
from app.schemas.synced_titles import AgendaBackfill, ContentPatch, EstimatedDuration, SyncedTitle

type SourceKind = Literal["personal_activity", "goal_task"]
type LocalTime = Annotated[
    time,
    AfterValidator(HabitConfig.local_time),
    Field(json_schema_extra={"pattern": r"^\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?$"}),
]
type IanaZone = Annotated[
    IanaZoneString, AfterValidator(HabitConfig.iana_zone), Field(description="Valid IANA time zone")
]


def validate_local_interval(day: date, start: time | None, end: time | None, zone: str) -> None:
    """Reject wall times we cannot represent without choosing a DST offset."""
    if start is None or end is None:
        return
    tz = ZoneInfo(zone)
    offsets = []
    for value in (start, end):
        wall = datetime.combine(day, value)
        candidates = set()
        for fold in (0, 1):
            instant = wall.replace(tzinfo=tz, fold=fold)
            try:
                round_trip = instant.astimezone(UTC).astimezone(tz).replace(tzinfo=None)
            except OverflowError as error:
                raise ValueError("Local time is outside the supported calendar range") from error
            if round_trip == wall:
                candidates.add(instant.utcoffset())
        if len(candidates) != 1:
            raise ValueError("Choose an unambiguous existing local time outside the clock change")
        offsets.append(candidates.pop())
    if offsets[0] != offsets[1]:
        raise ValueError("Split scheduled intervals at the clock change")


class AgendaConfig(ApiSchema):
    source_kind: SourceKind
    goal_task_id: UUID | None = None
    label_kind: HabitLabelKind | None = None
    label_key: LabelKey | None = None
    scheduled_date: date
    start_time: LocalTime | None = Field(default=None, description="Local time without offset")
    end_time: LocalTime | None = Field(default=None, description="Local time without offset")
    time_zone: IanaZone
    position: TaskPosition = 0

    @model_validator(mode="after")
    def consistent_config(self) -> Self:
        if (self.start_time is None) != (self.end_time is None):
            raise ValueError("Both local times must be supplied or cleared together")
        if self.start_time is not None and self.end_time is not None:
            if self.end_time <= self.start_time:
                raise ValueError("end_time must follow start_time on the same local date")
        if self.source_kind == "personal_activity":
            if self.goal_task_id is not None or self.label_kind is None:
                raise ValueError("Personal activities require a private label and no task")
            LocalLabelConfig(label_kind=self.label_kind, label_key=self.label_key)
        elif self.goal_task_id is None or self.label_kind is not None or self.label_key is not None:
            raise ValueError("Task planning requires a task and no duplicated label")
        return self


class AgendaContent(ApiSchema):
    title: SyncedTitle | None = None
    category: ContentCategory | None = None
    goal_id: UUID | None = None


class AgendaPlanningWrite(AgendaConfig):
    client_agenda_item_id: UUID
    estimated_duration_minutes: EstimatedDuration | None = None

    @model_validator(mode="after")
    def estimate_without_interval(self) -> Self:
        if self.start_time is not None and self.estimated_duration_minutes is not None:
            raise ValueError("An estimate is only accepted without a scheduled interval")
        return self


class AgendaCreate(AgendaPlanningWrite, AgendaContent):
    @model_validator(mode="after")
    def consistent_content(self) -> Self:
        if self.source_kind == "goal_task" and any(
            value is not None for value in (self.title, self.category, self.goal_id)
        ):
            raise ValueError("Task titles, categories and goals come from the task and its goal")
        return self


class AgendaReplacement(AgendaPlanningWrite):
    expected_updated_at: AwareDatetime


class AgendaUpdateConfig(AgendaConfig):
    is_completed: StrictBool = False

    @model_validator(mode="after")
    def supported_times(self) -> Self:
        validate_local_interval(self.scheduled_date, self.start_time, self.end_time, self.time_zone)
        return self


class AgendaPatch(ContentPatch[AgendaBackfill], AgendaContent):
    estimated_duration_minutes: EstimatedDuration | None = None
    scheduled_date: date | SkipJsonSchema[None] = None
    start_time: LocalTime | None = None
    end_time: LocalTime | None = None
    time_zone: IanaZone | SkipJsonSchema[None] = None
    position: TaskPosition | SkipJsonSchema[None] = None
    label_kind: HabitLabelKind | SkipJsonSchema[None] = None
    label_key: LabelKey | None = None
    is_completed: StrictBool | SkipJsonSchema[None] = None

    @model_validator(mode="after")
    def paired_times(self) -> Self:
        if ("start_time" in self.model_fields_set) != ("end_time" in self.model_fields_set):
            raise ValueError("Both local times must be supplied or cleared together")
        return self


class AgendaRead(AgendaConfig, AgendaContent):
    estimated_duration_minutes: EstimatedDuration | None = None
    id: UUID = Field(json_schema_extra={"readOnly": True})
    client_agenda_item_id: UUID
    completed_at: datetime | None = Field(json_schema_extra={"readOnly": True})
    archived_at: datetime | None = Field(json_schema_extra={"readOnly": True})
    created_at: datetime = Field(json_schema_extra={"readOnly": True})
    updated_at: datetime = Field(json_schema_extra={"readOnly": True})
    task: TaskRead | None = Field(json_schema_extra={"readOnly": True})
    cleared_content_fields: list[str] = Field(
        default_factory=list, json_schema_extra={"readOnly": True}
    )


class AgendaDay(ApiSchema):
    date: date
    scheduled_items: list[AgendaRead]
    unscheduled_items: list[AgendaRead]
    scheduled_habits: list[DailyHabit]
    unscheduled_habits: list[DailyHabit]
    flexible_habits: list[DailyHabit]
    unplanned_tasks: list[TaskRead]
    totals: dict[str, int]
    limit: int
    offset: int


class AgendaRange(ApiSchema):
    from_date: date
    to_date: date
    days: list[AgendaDay]
