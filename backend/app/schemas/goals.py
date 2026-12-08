from datetime import datetime
from typing import Annotated
from uuid import UUID

from pydantic import Field, StrictBool
from pydantic.json_schema import SkipJsonSchema

from app.domain.habits import HabitLabelKind
from app.domain.synced_content import ContentCategory
from app.schemas.local_labels import LabelKey, LocalLabelConfig
from app.schemas.mvp import ApiSchema
from app.schemas.synced_titles import (
    ContentPatch,
    GoalBackfill,
    GoalTimeframe,
    SyncedTitle,
    TitleBackfill,
)

type TaskPosition = Annotated[int, Field(strict=True, ge=0, le=2_147_483_647)]


class GoalCreate(LocalLabelConfig):
    client_goal_id: UUID
    title: SyncedTitle | None = None
    category: ContentCategory | None = None
    timeframe: GoalTimeframe | None = None


class GoalConfig(LocalLabelConfig):
    is_completed: StrictBool = False


class GoalLabelPatch(ApiSchema):
    label_kind: HabitLabelKind | SkipJsonSchema[None] = None
    label_key: LabelKey | None = None
    is_completed: StrictBool | SkipJsonSchema[None] = None


class GoalPatch(GoalLabelPatch, ContentPatch[GoalBackfill]):
    category: ContentCategory | None = None
    timeframe: GoalTimeframe | None = None


class GoalRead(LocalLabelConfig):
    id: UUID = Field(json_schema_extra={"readOnly": True})
    client_goal_id: UUID
    title: SyncedTitle | None = None
    category: ContentCategory | None = None
    timeframe: GoalTimeframe | None = None
    cleared_content_fields: list[str] = Field(
        default_factory=list, json_schema_extra={"readOnly": True}
    )
    completed_at: datetime | None = Field(json_schema_extra={"readOnly": True})
    archived_at: datetime | None = Field(json_schema_extra={"readOnly": True})
    created_at: datetime = Field(json_schema_extra={"readOnly": True})
    updated_at: datetime = Field(json_schema_extra={"readOnly": True})
    total_tasks: int = Field(default=0, ge=0, json_schema_extra={"readOnly": True})
    completed_tasks: int = Field(default=0, ge=0, json_schema_extra={"readOnly": True})
    progress_percentage: int = Field(default=0, ge=0, le=100, json_schema_extra={"readOnly": True})


class TaskConfig(LocalLabelConfig):
    position: TaskPosition = 0


class TaskCreate(TaskConfig):
    client_task_id: UUID
    title: SyncedTitle | None = None


class TaskUpdateConfig(TaskConfig):
    is_completed: StrictBool = False


class TaskPatch(GoalLabelPatch, ContentPatch[TitleBackfill]):
    position: TaskPosition | SkipJsonSchema[None] = None


class TaskRead(TaskConfig):
    id: UUID = Field(json_schema_extra={"readOnly": True})
    client_task_id: UUID
    goal_id: UUID
    title: SyncedTitle | None = None
    completed_at: datetime | None = Field(json_schema_extra={"readOnly": True})
    archived_at: datetime | None = Field(json_schema_extra={"readOnly": True})
    created_at: datetime = Field(json_schema_extra={"readOnly": True})
    updated_at: datetime = Field(json_schema_extra={"readOnly": True})
