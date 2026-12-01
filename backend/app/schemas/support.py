from typing import Literal, Self
from uuid import UUID

from pydantic import Field, model_validator

from app.domain.personal_messages import MessageTrigger
from app.schemas.mvp import ApiSchema
from app.schemas.personal_messages import PersonalMessageRead


class SupportContextQuery(ApiSchema):
    trigger: MessageTrigger
    goal_id: UUID | None = None
    intervention_id: UUID | None = None
    excluded_message_ids: list[UUID] = Field(default_factory=list, max_length=100)

    @model_validator(mode="after")
    def context_matches_trigger(self) -> Self:
        if self.trigger == MessageTrigger.START:
            if self.intervention_id is not None:
                raise ValueError("start cannot include an intervention")
        elif self.intervention_id is None or self.goal_id is not None:
            raise ValueError(
                "intervention contexts require their source and cannot override its goal"
            )
        return self


class SupportRecommendation(ApiSchema):
    origin: Literal["rules"] = "rules"
    version: Literal["support-rules-v1"] = "support-rules-v1"
    source: Literal["focus_events", "usage_metric", "none"] = "none"
    sample_size: int = 0
    observed_days: int = 0
    focus_minutes: int | None = None
    break_minutes: int | None = None
    reason: str


class SupportContextRead(ApiSchema):
    message_origin: Literal["user"] = "user"
    message: PersonalMessageRead | None = None
    message_trigger: MessageTrigger | None = None
    message_reason: str
    max_messages_per_24_hours: int
    recommendation: SupportRecommendation
