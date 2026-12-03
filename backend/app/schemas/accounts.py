import re
from email.errors import HeaderParseError
from email.headerregistry import Address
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


class EmailCodeRequest(ApiSchema):
    email: str = Field(min_length=3, max_length=254)

    @field_validator("email")
    @classmethod
    def valid_email(cls, value: str) -> str:
        value = EmailCredentials.valid_email(value)
        try:
            address = Address(addr_spec=value)
        except (ValueError, IndexError, HeaderParseError):
            raise ValueError("A valid email is required") from None
        if address.addr_spec != value:
            raise ValueError("A valid email is required")
        return value


class EmailCodeConfirm(EmailCodeRequest):
    code: SecretStr = Field(min_length=6, max_length=6)

    @field_validator("code")
    @classmethod
    def valid_code(cls, value: SecretStr) -> SecretStr:
        if not re.fullmatch(r"[0-9]{6}", value.get_secret_value()):
            raise ValueError("A six-digit code is required")
        return value


class PasswordResetAuthorization(ApiSchema):
    reset_token: str


class PasswordResetConfirm(EmailCodeRequest):
    reset_token: SecretStr = Field(min_length=43, max_length=43)
    password: SecretStr = Field(min_length=8, max_length=24)


class EmailVerificationStatus(ApiSchema):
    enabled: bool
    verified: bool
    via_google: bool = False


class EmailCodeAccepted(ApiSchema):
    message: str
