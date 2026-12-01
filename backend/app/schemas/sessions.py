from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import field_validator

from app.schemas.mvp import ApiSchema


class AnonymousSessionRotated(ApiSchema):
    profile_id: UUID
    session_token: str
    token_type: Literal["Bearer"]
    created_at: datetime


class AnonymousSessionRotate(ApiSchema):
    new_session_token: str

    @field_validator("new_session_token")
    @classmethod
    def validate_new_token(cls, value: str) -> str:
        from app.core.security import validate_session_token

        return validate_session_token(value)
