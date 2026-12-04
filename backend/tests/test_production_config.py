from secrets import token_hex

import pytest
from pydantic import SecretStr, ValidationError
from sqlalchemy.engine import make_url

from app.core.config import Settings


@pytest.fixture
def valid_production_config(
    monkeypatch: pytest.MonkeyPatch,
) -> dict[str, object]:
    variables = (
        "APP_ENV",
        "APP_DEBUG",
        "AUTH_DETAILED_ERRORS",
        "DB_ECHO",
        "POSTGRES_DB",
        "POSTGRES_USER",
        "POSTGRES_PASSWORD",
        "DATABASE_HOST",
        "DB_SSLMODE",
        "PUBLIC_BASE_URL",
        "FORWARDED_ALLOW_IPS",
        "RATE_LIMIT_SECRET",
        "METRICS_AUTH_TOKEN",
    )

    for name in variables:
        monkeypatch.delenv(name, raising=False)

    return {
        "app_env": "production",
        "app_debug": False,
        "db_echo": False,
        "postgres_db": "eunora",
        "postgres_user": "eunora_app",
        "postgres_password": SecretStr(token_hex(32)),
        "database_host": "db",
        "db_sslmode": "verify-full",
        "public_base_url": "https://api.example.com",
        "forwarded_allow_ips": "192.0.2.10",
        "rate_limit_secret": SecretStr(token_hex(32)),
        "metrics_auth_token": SecretStr(token_hex(32)),
    }


def test_secure_production_configuration_is_accepted(
    valid_production_config: dict[str, object],
) -> None:
    config = Settings(_env_file=None, **valid_production_config)

    assert config.app_env == "production"
    assert config.app_debug is False
    assert config.db_echo is False

    url = make_url(config.database_url)
    assert url.drivername == "postgresql+psycopg"
    assert url.database == "eunora"
    assert url.host == "db"
    assert url.query["sslmode"] == "verify-full"


def test_production_accepts_cgnat_proxy_network(
    valid_production_config: dict[str, object],
) -> None:
    candidate = dict(valid_production_config)
    candidate["forwarded_allow_ips"] = "100.64.0.0/10,127.0.0.1"

    config = Settings(_env_file=None, **candidate)

    assert config.forwarded_allow_ips == "100.64.0.0/10,127.0.0.1"


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("app_debug", True),
        ("auth_detailed_errors", True),
        ("db_echo", True),
        ("postgres_db", "invalid"),
        ("postgres_user", "invalid"),
        ("postgres_password", "change-me-local-only"),
        ("database_host", "localhost"),
        ("database_host", "../../database"),
        ("db_sslmode", "disable"),
        ("public_base_url", "http://api.example.com"),
        ("public_base_url", "https://api.example.com/private"),
        ("forwarded_allow_ips", "*"),
        ("forwarded_allow_ips", "0.0.0.0/0"),
        ("forwarded_allow_ips", "::/0"),
        ("forwarded_allow_ips", "untrusted-proxy"),
        ("rate_limit_secret", "change-me-generate-64-hex-characters"),
        ("metrics_auth_token", "a" * 64),
    ],
)
def test_insecure_production_configuration_is_rejected(
    valid_production_config: dict[str, object],
    field: str,
    value: object,
) -> None:
    candidate = dict(valid_production_config)
    candidate[field] = value

    with pytest.raises(ValidationError):
        Settings(_env_file=None, **candidate)


@pytest.mark.parametrize(
    "field",
    [
        "postgres_password",
        "rate_limit_secret",
        "metrics_auth_token",
        "public_base_url",
        "forwarded_allow_ips",
    ],
)
def test_missing_production_configuration_is_rejected(
    valid_production_config: dict[str, object],
    field: str,
) -> None:
    candidate = dict(valid_production_config)
    candidate.pop(field)

    with pytest.raises(ValidationError):
        Settings(_env_file=None, **candidate)


def test_database_url_escapes_special_password_characters(
    valid_production_config: dict[str, object],
) -> None:
    password = "V8@q2!Y4/z7$K9#n6*R3p5%T1"
    candidate = dict(valid_production_config)
    candidate["postgres_password"] = SecretStr(password)

    config = Settings(_env_file=None, **candidate)

    assert make_url(config.database_url).password == password


def test_configuration_errors_do_not_reveal_password(
    valid_production_config: dict[str, object],
) -> None:
    candidate = dict(valid_production_config)
    password = "change-me-private-database-password"
    candidate["postgres_password"] = password

    with pytest.raises(ValidationError) as exc:
        Settings(_env_file=None, **candidate)

    assert password not in str(exc.value)


def test_development_keeps_local_configuration_available(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("APP_DEBUG", "true")
    monkeypatch.setenv("DB_ECHO", "true")

    config = Settings(_env_file=None)

    assert config.app_env == "development"
    assert config.app_debug is True
    assert config.db_echo is True
    assert "sslmode=verify-full" not in config.database_url
