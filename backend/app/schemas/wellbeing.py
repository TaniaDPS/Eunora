from typing import Annotated, Literal
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import AwareDatetime, Field, field_validator

from app.schemas.mvp import ApiSchema


class WellbeingCheckInValues(ApiSchema):
    recorded_at: AwareDatetime
    time_zone: str = Field(min_length=1, max_length=100)
    mood: Annotated[int, Field(strict=True, ge=1, le=5)]
    energy: Annotated[int, Field(strict=True, ge=1, le=5)]

    @field_validator("time_zone")
    @classmethod
    def valid_zone(cls, value: str) -> str:
        try:
            ZoneInfo(value)
        except (ZoneInfoNotFoundError, ValueError):
            raise ValueError("Expected an IANA time zone") from None
        return value


class WellbeingCheckInCreate(WellbeingCheckInValues):
    consent_event_at: AwareDatetime
    consent_notice_version: str = Field(min_length=1, max_length=30)


class WellbeingCheckInRead(WellbeingCheckInValues):
    id: UUID


class WellbeingExport(ApiSchema):
    schema_version: Literal["wellbeing-v1"] = "wellbeing-v1"
    check_ins: list[WellbeingCheckInRead]
