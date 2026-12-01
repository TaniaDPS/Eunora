import re
from typing import Literal
from uuid import UUID

from pydantic import Field, SecretStr, field_validator

from app.core.security import validate_session_token
from app.schemas.mvp import ApiSchema, DisplayNameUpdate


class EmailCredentials(ApiSchema):
    email: str = Field(min_length=3, max_length=254)
    password: SecretStr = Field(min_length=8, max_length=24)

    @field_validator("email")
    @classmethod
    def valid_email(cls, value: str) -> str:
        value = value.strip().lower()
        if not value.isascii() or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", value):
            raise ValueError("A valid email is required")
        return value


class EmailRegistration(EmailCredentials):
    display_name: str | None = Field(default=None, min_length=1, max_length=40)

    @field_validator("display_name", mode="before")
    @classmethod
    def normalize_name(cls, value: object) -> object:
        return DisplayNameUpdate.normalize_name(value)


class EmailLogin(EmailCredentials):
    password: SecretStr = Field(min_length=8, max_length=128)
    client_session_token: str

    @field_validator("client_session_token")
    @classmethod
    def valid_token(cls, value: str) -> str:
        return validate_session_token(value)


class AccountRead(ApiSchema):
    profile_id: UUID
    email: str


class AccountSession(AccountRead):
    session_token: str
    token_type: str = "Bearer"


class GoogleLogin(ApiSchema):
    id_token: SecretStr = Field(min_length=1, max_length=8192)
    client_session_token: str
    privacy_notice_acknowledged: Literal[True]
    privacy_notice_version: str = Field(min_length=1, max_length=30)
    display_name: str | None = Field(default=None, min_length=1, max_length=40)

    @field_validator("display_name", mode="before")
    @classmethod
    def normalize_name(cls, value: object) -> object:
        return DisplayNameUpdate.normalize_name(value)

    @field_validator("client_session_token")
    @classmethod
    def valid_token(cls, value: str) -> str:
        return validate_session_token(value)


class GoogleAccountSession(AccountSession):
    created: bool = False
