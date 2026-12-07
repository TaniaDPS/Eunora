import re
from functools import lru_cache
from ipaddress import ip_address, ip_network
from pathlib import Path
from typing import Literal, Self

from pydantic import AwareDatetime, Field, HttpUrl, SecretStr, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy import URL


def _safe_production_secret(value: str, min_length: int) -> bool:
    lowered = value.lower()
    placeholders = (
        "invalid",
        "change-me",
        "changeme",
        "local-only",
        "placeholder",
        "example",
        "unit-test",
        "test-token",
        "password",
    )
    return (
        len(value) >= min_length
        and len(set(value)) >= 8
        and not any(marker in lowered for marker in placeholders)
    )


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
        case_sensitive=False,
        hide_input_in_errors=True,
    )

    app_name: str = "Bienestar Digital API"
    app_env: Literal["development", "test", "production"] = "development"
    app_debug: bool = False
    api_v1_prefix: str = "/api/v1"
    cors_allowed_origins: list[str] = []

    postgres_db: str = "invalid"
    postgres_user: str = "invalid"
    postgres_password: SecretStr = SecretStr("invalid")
    database_host: str = "localhost"
    database_port: int = Field(default=5432, ge=1, le=65_535)
    db_echo: bool = False
    db_sslmode: Literal["disable", "verify-full"] = "disable"
    expected_db_revision: str = "20261207_0030"

    google_client_id: str = ""
    email_auth_enabled: bool = False
    auth_detailed_errors: bool = False
    gmail_sender_email: str = ""
    gmail_client_id: str = ""
    gmail_client_secret: SecretStr = SecretStr("")
    gmail_refresh_token: SecretStr = SecretStr("")
    email_code_secret: SecretStr = SecretStr("")

    @model_validator(mode="after")
    def email_auth_configuration(self) -> Self:
        if self.email_auth_enabled and (
            not self.gmail_sender_email.strip()
            or not self.gmail_client_id.strip()
            or not self.gmail_client_secret.get_secret_value().strip()
            or not self.gmail_refresh_token.get_secret_value().strip()
            or not _safe_production_secret(self.email_code_secret.get_secret_value(), 32)
        ):
            raise ValueError("EMAIL_AUTH_ENABLED requires Gmail credentials and EMAIL_CODE_SECRET")
        return self

    public_base_url: HttpUrl | None = None
    forwarded_allow_ips: str = ""

    anonymous_token_bytes: int = Field(default=32, ge=32, le=64)
    metrics_auth_token: SecretStr = SecretStr("")
    rate_limit_enabled: bool = False
    rate_limit_secret: SecretStr = SecretStr(
        "local-only-rate-limit-secret-change-before-production"
    )

    privacy_notice_version: str = Field(default="privacy-v1", min_length=1, max_length=30)
    usage_metrics_notice_version: str = Field(default="consent-v1", min_length=1, max_length=30)
    usage_metrics_general_notice_version: str = Field(
        default="usage-general-v1", min_length=1, max_length=30
    )
    general_usage_capture_enabled: bool = False
    ml_shadow_enabled: bool = False
    ml_shadow_model_dir: Path | None = None
    ml_shadow_release_sha256: str | None = None
    model_training_notice_version: str = Field(default="consent-v1", min_length=1, max_length=30)
    wellbeing_notice_version: str = Field(default="wellbeing-v2", min_length=1, max_length=30)
    metric_max_clock_skew_seconds: int = Field(default=300, ge=0, le=3_600)
    metric_intervention_max_age_seconds: int = Field(default=900, ge=60, le=86_400)

    @model_validator(mode="after")
    def usage_notice_scopes_must_differ(self) -> Self:
        if self.usage_metrics_general_notice_version == self.usage_metrics_notice_version:
            raise ValueError("General usage must have a distinct consent notice version")
        return self

    detection_strategy_name: str = "rules"
    detection_backend: Literal["rules", "random_forest"] = "rules"
    detection_model_path: str | None = Field(default=None, repr=False)
    detection_model_sha256: str | None = Field(default=None, repr=False)
    detection_privacy_reviewed_at: AwareDatetime | None = None
    detection_strategy_version: str = Field(
        default="rules-v1.1",
        min_length=1,
        max_length=50,
        pattern=r"^[A-Za-z0-9][A-Za-z0-9._-]*$",
    )
    detection_min_off_task_seconds: int = Field(default=300, ge=60)
    detection_window_share_threshold: float = Field(default=0.20, gt=0.0, le=1.0)
    detection_planned_share_threshold: float = Field(default=0.20, gt=0.0, le=1.0)
    detection_min_openings: int = Field(default=3, ge=1, le=100)

    @model_validator(mode="after")
    def detection_configuration(self) -> Self:
        if self.detection_backend == "rules" and self.detection_strategy_name != "rules":
            raise ValueError("rules backend requires DETECTION_STRATEGY_NAME=rules")
        if self.detection_backend == "random_forest":
            if not self.detection_model_path or not self.detection_model_path.strip():
                raise ValueError("random_forest requires DETECTION_MODEL_PATH")
            if not self.detection_model_sha256 or not re.fullmatch(
                r"[a-fA-F0-9]{64}", self.detection_model_sha256
            ):
                raise ValueError(
                    "random_forest requires DETECTION_MODEL_SHA256 (64 hex characters)"
                )
        return self

    @model_validator(mode="after")
    def production_security_guards(self) -> Self:
        if self.app_env != "production":
            return self

        if self.auth_detailed_errors:
            raise ValueError("production requires AUTH_DETAILED_ERRORS=false")

        if self.app_debug or self.db_echo:
            raise ValueError("production forbids APP_DEBUG=true and DB_ECHO=true")

        for name, value, length in (
            ("POSTGRES_PASSWORD", self.postgres_password.get_secret_value(), 24),
            ("RATE_LIMIT_SECRET", self.rate_limit_secret.get_secret_value(), 32),
            ("METRICS_AUTH_TOKEN", self.metrics_auth_token.get_secret_value(), 32),
        ):
            if not _safe_production_secret(value, length):
                raise ValueError(f"production requires a secure {name}")

        for name, value in (
            ("POSTGRES_DB", self.postgres_db),
            ("POSTGRES_USER", self.postgres_user),
        ):
            if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]{0,62}", value) or value.lower() in {
                "invalid",
                "postgres",
                "root",
                "test",
            }:
                raise ValueError(f"production requires a valid non-default {name}")

        host = self.database_host
        try:
            address = ip_address(host)
        except ValueError:
            if (
                not re.fullmatch(
                    r"[A-Za-z0-9](?:[A-Za-z0-9.-]{0,251}[A-Za-z0-9])?",
                    host,
                )
                or ".." in host
                or host.lower() in {"localhost", "invalid"}
            ):
                raise ValueError("production requires a valid DATABASE_HOST") from None
        else:
            if address.is_loopback or address.is_unspecified:
                raise ValueError("production requires a non-loopback DATABASE_HOST")

        if self.db_sslmode != "verify-full":
            raise ValueError("production requires DB_SSLMODE=verify-full")

        public_url = self.public_base_url
        if (
            public_url is None
            or public_url.scheme != "https"
            or public_url.host is None
            or public_url.host.lower() in {"localhost", "invalid"}
            or public_url.username is not None
            or public_url.password is not None
            or public_url.path not in ("", "/")
            or public_url.query is not None
            or public_url.fragment is not None
        ):
            raise ValueError("production requires PUBLIC_BASE_URL with an HTTPS origin")

        entries = [item.strip() for item in self.forwarded_allow_ips.split(",")]

        if not entries or any(not entry or entry == "*" for entry in entries):
            raise ValueError("production requires explicit FORWARDED_ALLOW_IPS")

        for entry in entries:
            try:
                network = ip_network(entry, strict=False)
            except ValueError as exc:
                raise ValueError(
                    "FORWARDED_ALLOW_IPS must contain IP addresses or CIDR networks"
                ) from exc

            if network.prefixlen == 0:
                raise ValueError("production forbids unrestricted FORWARDED_ALLOW_IPS")

        return self

    def database_url_for(self, database_name: str) -> str:
        return URL.create(
            drivername="postgresql+psycopg",
            username=self.postgres_user,
            password=self.postgres_password.get_secret_value(),
            host=self.database_host,
            port=self.database_port,
            database=database_name,
            query=({"sslmode": "verify-full"} if self.db_sslmode == "verify-full" else {}),
        ).render_as_string(hide_password=False)

    @property
    def database_url(self) -> str:
        return self.database_url_for(self.postgres_db)


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
