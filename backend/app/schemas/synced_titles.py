from typing import Annotated, Self

from pydantic import AfterValidator, Field, model_validator
from pydantic.json_schema import SkipJsonSchema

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
