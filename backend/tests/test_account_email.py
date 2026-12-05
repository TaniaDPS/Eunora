from contextlib import asynccontextmanager
from datetime import timedelta
from unittest.mock import AsyncMock, Mock

import pytest
from pydantic import SecretStr

from app.api.routes import accounts as routes
from app.core import gmail_mail
from app.core.config import settings
from app.core.errors import AppError
from app.core.security import generate_session_token
from app.db.base import utc_now
from app.models import Account, AccountVerificationCode
from app.services import account_email
from app.services.accounts import password_hash
from tests.test_owner_isolation import owners_client as owners_client

EMAIL = "persona@example.org"
PASSWORD = "Una clave privada de 16"
NEW_PASSWORD = "Una clave nueva 123"
PREFIX = "/api/v1/auth"


@pytest.fixture
def email_auth(owners_client, monkeypatch):
    monkeypatch.setattr(settings, "email_auth_enabled", True)
    monkeypatch.setattr(settings, "auth_detailed_errors", False)
    monkeypatch.setattr(settings, "email_code_secret", SecretStr("a7b8c9d0" * 8))
    # The owner fixture is SQLite; real shared quotas need PostgreSQL integration tests.
    limiter = AsyncMock()
    monkeypatch.setattr(routes, "enforce_rate_limit", limiter)
    monkeypatch.setattr(account_email, "enforce_rate_limit", limiter)

    @asynccontextmanager
    async def mock_session():
        try:
            yield owners_client.db
        finally:
            owners_client.store.rollback()

    # The real background task uses a fresh session. Reuse the isolated SQLite
    # fixture here only; PostgreSQL tests exercise the real session factory.
    monkeypatch.setattr(account_email, "reset_session_factory", lambda db: mock_session)
    sender = Mock()
    monkeypatch.setattr(gmail_mail, "send_code", sender)
    return sender


async def post(h, path, body, headers=None):
    return await h.client.post(PREFIX + path, json=body, headers=headers)


async def verify(h, owner, sender):
    request = await post(h, "/email-verification/request", {"email": EMAIL}, owner.headers)
    assert request.status_code == 202, request.text
    code = sender.call_args.args[1]
    confirmation = await post(
        h, "/email-verification/confirm", {"email": EMAIL, "code": code}, owner.headers
    )
    assert confirmation.status_code == 200, confirmation.text
    return code


async def test_registration_requires_same_profile_and_email_proof(owners_client, email_auth):
    h = owners_client
    owner, other = h.owners
    body = {"email": EMAIL, "password": PASSWORD, "display_name": "Apodo"}
    assert (await post(h, "/register", body, owner.headers)).status_code == 409
    code = await verify(h, owner, email_auth)
    assert (await post(h, "/register", body, other.headers)).status_code == 409
    assert (
        await post(h, "/register", {**body, "email": "other@example.org"}, owner.headers)
    ).status_code == 409
    confirmed_again = await post(
        h, "/email-verification/confirm", {"email": EMAIL, "code": code}, owner.headers
    )
    assert confirmed_again.status_code == 401
    assert (await post(h, "/register", body, owner.headers)).status_code == 201
    assert h.store.get(Account, owner.profile_id).email_verified_at is not None
    assert h.store.get(AccountVerificationCode, (owner.profile_id, account_email.VERIFY)) is None
    status = await h.client.get(PREFIX + "/email-verification/status", headers=owner.headers)
    assert status.json() == {"enabled": True, "verified": True, "via_google": False}
    assert (await post(h, "/register", body, owner.headers)).status_code == 201


async def test_legacy_verification_and_password_reset(owners_client, email_auth):
    h = owners_client
    owner = h.owners[0]
    h.store.add(
        Account(profile_id=owner.profile_id, email=EMAIL, password_hash=password_hash(PASSWORD))
    )
    h.store.commit()
    login = {
        "email": EMAIL,
        "password": PASSWORD,
        "client_session_token": generate_session_token(),
    }
    assert (await post(h, "/login", login)).status_code == 200
    before = await post(h, "/password-reset/request", {"email": EMAIL})
    missing = await post(h, "/password-reset/request", {"email": "missing@example.org"})
    assert before.status_code == missing.status_code == 202
    assert before.json() == missing.json()
    email_auth.assert_not_called()
    await verify(h, owner, email_auth)
    assert (await post(h, "/password-reset/request", {"email": EMAIL})).status_code == 202
    code = email_auth.call_args.args[1]
    assert (
        await post(
            h, "/password-reset/confirm", {"email": EMAIL, "code": code, "password": NEW_PASSWORD}
        )
    ).status_code == 422
    wrong = "000000" if code != "000000" else "000001"
    assert (
        await post(h, "/password-reset/verify", {"email": EMAIL, "code": wrong})
    ).status_code == 401
    proof = await post(h, "/password-reset/verify", {"email": EMAIL, "code": code})
    assert proof.status_code == 200
    token = proof.json()["reset_token"]
    assert len(token) == 43
    assert (
        await post(h, "/password-reset/verify", {"email": EMAIL, "code": code})
    ).status_code == 401
    reset = {"email": EMAIL, "reset_token": token, "password": NEW_PASSWORD}
    assert (
        await post(h, "/password-reset/confirm", {**reset, "reset_token": "x" * 43})
    ).status_code == 401
    assert (await post(h, "/password-reset/confirm", reset)).status_code == 200
    assert (await post(h, "/password-reset/confirm", reset)).status_code == 401
    assert (await h.client.get(PREFIX + "/me", headers=owner.headers)).status_code == 401
    assert (await post(h, "/login", login)).status_code == 401
    new_login = {
        **login,
        "password": NEW_PASSWORD,
        "client_session_token": generate_session_token(),
    }
    assert (await post(h, "/login", new_login)).status_code == 200
    assert h.store.get(Account, owner.profile_id).email_verified_at is not None


async def test_attempt_limit_expiration_and_resend(owners_client, email_auth):
    h = owners_client
    owner = h.owners[0]
    path = "/email-verification/request"
    assert (await post(h, path, {"email": EMAIL}, owner.headers)).status_code == 202
    code = email_auth.call_args.args[1]
    assert (await post(h, path, {"email": EMAIL}, owner.headers)).status_code == 429
    wrong = "000000" if code != "000000" else "000001"
    for _ in range(5):
        assert (
            await post(
                h, "/email-verification/confirm", {"email": EMAIL, "code": wrong}, owner.headers
            )
        ).status_code == 401
    row = h.store.get(AccountVerificationCode, (owner.profile_id, account_email.VERIFY))
    assert row.failed_attempts == 5
    assert code != row.code_digest
    assert (
        await post(h, "/email-verification/confirm", {"email": EMAIL, "code": code}, owner.headers)
    ).status_code == 401
    row.created_at = utc_now() - timedelta(minutes=11)
    row.expires_at = utc_now() - timedelta(minutes=1)
    h.store.commit()
    assert (await post(h, path, {"email": EMAIL}, owner.headers)).status_code == 202
    row = h.store.get(AccountVerificationCode, (owner.profile_id, account_email.VERIFY))
    assert row.failed_attempts == 0
    row.expires_at = utc_now() - timedelta(seconds=1)
    h.store.commit()
    assert (
        await post(
            h,
            "/email-verification/confirm",
            {"email": EMAIL, "code": email_auth.call_args.args[1]},
            owner.headers,
        )
    ).status_code == 401


async def test_google_not_reset_and_mail_failure(owners_client, email_auth):
    h = owners_client
    owner, other = h.owners
    h.store.add(Account(profile_id=owner.profile_id, email=EMAIL, google_sub="google-sub"))
    h.store.commit()
    assert (await post(h, "/password-reset/request", {"email": EMAIL})).status_code == 202
    email_auth.assert_not_called()
    status = await h.client.get(PREFIX + "/email-verification/status", headers=owner.headers)
    assert status.json() == {"enabled": True, "verified": True, "via_google": True}
    email_auth.side_effect = AppError(503, "email_unavailable", "No pudimos enviar el correo.")
    result = await post(
        h, "/email-verification/request", {"email": "other@example.org"}, other.headers
    )
    assert result.status_code == 503
    assert h.store.get(AccountVerificationCode, (other.profile_id, account_email.VERIFY)) is None


async def test_disabled_flag_preserves_old_registration(owners_client, monkeypatch):
    monkeypatch.setattr(settings, "email_auth_enabled", False)
    monkeypatch.setattr(settings, "auth_detailed_errors", False)
    h = owners_client
    owner = h.owners[0]
    assert (await post(h, "/password-reset/request", {"email": EMAIL})).status_code == 503
    assert (
        await post(h, "/register", {"email": EMAIL, "password": PASSWORD}, owner.headers)
    ).status_code == 201


async def test_reset_grant_expiration(owners_client, email_auth):
    h = owners_client
    owner = h.owners[0]
    h.store.add(
        Account(
            profile_id=owner.profile_id,
            email=EMAIL,
            password_hash=password_hash(PASSWORD),
            email_verified_at=utc_now(),
        )
    )
    h.store.commit()
    assert (await post(h, "/password-reset/request", {"email": EMAIL})).status_code == 202
    code = email_auth.call_args.args[1]
    proof = await post(h, "/password-reset/verify", {"email": EMAIL, "code": code})
    assert proof.status_code == 200
    row = h.store.get(AccountVerificationCode, (owner.profile_id, account_email.RESET))
    row.expires_at = utc_now() - timedelta(seconds=1)
    h.store.commit()
    assert (
        await post(
            h,
            "/password-reset/confirm",
            {"email": EMAIL, "reset_token": proof.json()["reset_token"], "password": NEW_PASSWORD},
        )
    ).status_code == 401


async def test_email_rate_limit_scopes_are_separate(owners_client, email_auth):
    h = owners_client
    owner = h.owners[0]
    assert (
        await post(h, "/email-verification/request", {"email": EMAIL}, owner.headers)
    ).status_code == 202
    assert (await post(h, "/password-reset/request", {"email": EMAIL})).status_code == 202
    calls = routes.enforce_rate_limit.await_args_list
    scopes = [call.kwargs["scope"] for call in calls]
    assert scopes.count("email-verify-issue") == 2
    assert scopes.count("email-reset-issue") == 2
    assert scopes.count("email-code-daily") == 1


async def test_detailed_account_errors_and_delivery(owners_client, email_auth, monkeypatch):
    monkeypatch.setattr(settings, "auth_detailed_errors", True)
    h = owners_client
    owner, other = h.owners
    path = "/password-reset/request"
    missing = await post(h, path, {"email": "missing@example.org"})
    assert missing.status_code == 409
    assert missing.json()["error"]["code"] == "account_not_found"
    h.store.add(
        Account(profile_id=owner.profile_id, email=EMAIL, password_hash=password_hash(PASSWORD))
    )
    h.store.add(Account(profile_id=other.profile_id, email="google@example.org", google_sub="g"))
    h.store.commit()
    for email, expected in (
        (EMAIL, "email_not_verified"),
        ("google@example.org", "account_uses_google"),
    ):
        response = await post(h, path, {"email": email})
        assert response.status_code == 409
        assert response.json()["error"]["code"] == expected
    email_auth.assert_not_called()
    for email, expected in (
        ("missing@example.org", "account_not_found"),
        (EMAIL, "incorrect_password"),
        ("google@example.org", "account_uses_google"),
    ):
        response = await post(
            h,
            "/login",
            {
                "email": email,
                "password": "Incorrecta123",
                "client_session_token": generate_session_token(),
            },
        )
        assert response.status_code == 401
        assert response.json()["error"]["code"] == expected
        assert "Incorrecta123" not in response.text
    h.store.get(Account, owner.profile_id).email_verified_at = utc_now()
    h.store.commit()
    email_auth.side_effect = AppError(503, "email_unavailable", "No pudimos enviar el correo.")
    assert (await post(h, path, {"email": EMAIL})).status_code == 503
    assert h.store.get(AccountVerificationCode, (owner.profile_id, account_email.RESET)) is None
    email_auth.side_effect = None
    accepted = await post(h, path, {"email": EMAIL})
    assert accepted.status_code == 202
    assert accepted.json()["message"] == "Enviamos un código a tu correo."
    assert (await post(h, path, {"email": EMAIL})).status_code == 429


@pytest.mark.parametrize("status_code", [429, 503])
async def test_public_reset_does_not_reveal_global_quota_failure(
    owners_client, email_auth, status_code
):
    h = owners_client
    owner = h.owners[0]
    h.store.add(
        Account(
            profile_id=owner.profile_id,
            email=EMAIL,
            password_hash=password_hash(PASSWORD),
            email_verified_at=utc_now(),
        )
    )
    h.store.commit()
    limiter = routes.enforce_rate_limit

    async def deny_global(*args, **kwargs):
        if kwargs["scope"] == "email-code-daily":
            code = "rate_limit_exceeded" if status_code == 429 else "rate_limit_unavailable"
            raise AppError(status_code, code, "Unavailable")

    limiter.side_effect = deny_global
    eligible = await post(h, "/password-reset/request", {"email": EMAIL})
    missing = await post(h, "/password-reset/request", {"email": "missing@example.org"})
    assert eligible.status_code == missing.status_code == 202
    assert eligible.json() == missing.json()
    assert "Retry-After" not in eligible.headers
    assert h.store.get(AccountVerificationCode, (owner.profile_id, account_email.RESET)) is None
    email_auth.assert_not_called()
    assert sum(call.kwargs["scope"] == "email-code-daily" for call in limiter.await_args_list) == 1
