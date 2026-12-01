from datetime import datetime
from typing import Annotated
from uuid import UUID

from pydantic import AfterValidator, Field, StrictBool, StringConstraints
from pydantic.json_schema import SkipJsonSchema

from app.domain.personal_messages import MessageTrigger
from app.schemas.mvp import ApiSchema


def validate_content(value: str) -> str:
    if not value.strip() or "\x00" in value or any(0xD800 <= ord(c) <= 0xDFFF for c in value):
        raise ValueError("content must contain non-whitespace text and valid Unicode without NUL")
    return value


type MessageContent = Annotated[
    str,
    StringConstraints(strict=True, min_length=1, max_length=120),
    AfterValidator(validate_content),
]


def validate_triggers(values: list[MessageTrigger]) -> list[MessageTrigger]:
    if len(set(values)) != len(values):
        raise ValueError("triggers must be unique")
    return [trigger for trigger in MessageTrigger if trigger in values]


type MessageTriggers = Annotated[
    list[MessageTrigger], Field(min_length=1, max_length=3), AfterValidator(validate_triggers)
]

INTENTION_DESCRIPTION = (
    "UUID of an owned GuidingIntention (/guiding-intentions), not the technical Intention. "
    "Send null to unlink."
)


class PersonalMessageCreate(ApiSchema):
    client_message_id: UUID | None = None
    content: MessageContent
    triggers: MessageTriggers
    active: StrictBool = True
    intention_id: UUID | None = Field(default=None, description=INTENTION_DESCRIPTION)
    goal_id: UUID | None = None


class PersonalMessagePatch(ApiSchema):
    content: MessageContent | SkipJsonSchema[None] = None
    triggers: MessageTriggers | SkipJsonSchema[None] = None
    active: StrictBool | SkipJsonSchema[None] = None
    intention_id: UUID | None = Field(default=None, description=INTENTION_DESCRIPTION)
    goal_id: UUID | None = None


class PersonalMessageRead(PersonalMessageCreate):
    id: UUID = Field(json_schema_extra={"readOnly": True})
    created_at: datetime = Field(json_schema_extra={"readOnly": True})
    updated_at: datetime = Field(json_schema_extra={"readOnly": True})
