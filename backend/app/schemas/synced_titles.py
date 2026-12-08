import re
from datetime import date as Date
from typing import Annotated, Self
from uuid import UUID

from pydantic import AfterValidator, BeforeValidator, Field, model_validator
from pydantic.json_schema import SkipJsonSchema

from app.domain.synced_content import ContentCategory, TimeframeMode
from app.schemas.mvp import ApiSchema

TITLE_MAX_LENGTH = 200


def validate_title(value: str) -> str:
    if not value.strip():
        raise ValueError("Title must contain non-whitespace text")
    if "\x00" in value or any("\ud800" <= character <= "\udfff" for character in value):
        raise ValueError("Title must be valid Unicode without NUL characters")
    return value


type SyncedTitle = Annotated[
    str,
    Field(strict=True, min_length=1, max_length=TITLE_MAX_LENGTH),
    AfterValidator(validate_title),
]


class TitlePatch(ApiSchema):
    title: SyncedTitle | None = Field(
        default=None,
        description="Rename with the If-Match header. Omission or null preserves the title.",
    )
    title_if_missing: SyncedTitle | SkipJsonSchema[None] = Field(
        default=None,
        description="Fill a missing title. Existing titles are preserved. Send this field alone.",
    )

    @model_validator(mode="after")
    def separate_initial_sync(self) -> Self:
        if "title_if_missing" in self.model_fields_set and (
            self.title_if_missing is None or self.model_fields_set != {"title_if_missing"}
        ):
            raise ValueError("title_if_missing must be a non-null title sent on its own")
        return self


type EstimatedDuration = Annotated[int, Field(strict=True, ge=1, le=1439)]


def parse_civil_date(value: object) -> object:
    if isinstance(value, str):
        if re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", value):
            try:
                return Date.fromisoformat(value)
            except ValueError:
                pass
        raise ValueError("Choose a valid calendar date in YYYY-MM-DD format")
    return value


class GoalTimeframe(ApiSchema):
    mode: TimeframeMode
    date: Annotated[Date, Field(strict=True), BeforeValidator(parse_civil_date)] | None = None

    @model_validator(mode="after")
    def consistent_date(self) -> Self:
        if (self.mode == "date") != (self.date is not None):
            raise ValueError("A calendar date is required only for date mode")
        return self


class TitleBackfill(ApiSchema):
    title: SyncedTitle | SkipJsonSchema[None] = None

    @model_validator(mode="after")
    def nonempty_values(self) -> Self:
        fields = self.model_fields_set
        if not fields or any(getattr(self, field) is None for field in fields):
            raise ValueError("content_if_missing requires non-null field values")
        return self


class CategoryBackfill(TitleBackfill):
    category: ContentCategory | SkipJsonSchema[None] = None


class GoalBackfill(CategoryBackfill):
    timeframe: GoalTimeframe | SkipJsonSchema[None] = None


class AgendaBackfill(CategoryBackfill):
    goal_id: UUID | SkipJsonSchema[None] = None
    estimated_duration_minutes: EstimatedDuration | SkipJsonSchema[None] = None


class ContentPatch[BackfillT: TitleBackfill](TitlePatch):
    content_if_missing: BackfillT | SkipJsonSchema[None] = None

    @model_validator(mode="after")
    def separate_backfill(self) -> Self:
        if "content_if_missing" in self.model_fields_set and (
            self.content_if_missing is None or self.model_fields_set != {"content_if_missing"}
        ):
            raise ValueError("content_if_missing must be sent on its own")
        return self
