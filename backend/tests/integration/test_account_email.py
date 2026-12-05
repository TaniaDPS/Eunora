"""Exercise email authentication against migrated PostgreSQL, never real Gmail."""

import asyncio
from secrets import token_hex
from unittest.mock import Mock
from uuid import UUID, uuid4

import pytest
import pytest_asyncio
from pydantic import SecretStr
from sqlalchemy import delete, func, select, text

from app.api.rate_limits import _subject_digest, enforce_rate_limit
from app.core import gmail_mail
from app.core.config import settings
from app.core.security import generate_session_token
from app.db.base import utc_now
from app.models import (
    Account,
    AccountVerificationCode,
    AnonymousProfile,
    AnonymousSession,
    RateLimitBucket,
)
from app.services import account_email
from app.services.accounts import password_hash, password_matches
from tests.integration.test_anonymous_flow import authorization, create_session

pytestmark = pytest.mark.integration
PREFIX = "/api/v1/auth"
PASSWORD = "Una clave privada de 16"
NEW_PASSWORD = "Una clave nueva 123"


@pytest.fixture
def email_auth(monkeypatch):
    monkeypatch.setattr(settings, "email_auth_enabled", True)
    monkeypatch.setattr(settings, "auth_detailed_errors", False)
    monkeypatch.setattr(settings, "email_code_secret", SecretStr(token_hex(32)))
    monkeypatch.setattr(settings, "rate_limit_secret", SecretStr(token_hex(32)))
    # Email route limits are forced on; disable only the unrelated general
    # IP limit so it cannot mask the per-email and per-purpose assertions.
    monkeypatch.setattr(settings, "rate_limit_enabled", False)
    sender = Mock()
    monkeypatch.setattr(gmail_mail, "send_code", sender)
    return sender


def address():
    return f"{uuid4().hex}@example.org"


async def seed_account(client, session_factory, *, verified=True, google=False):
    profile, token = await create_session(client)
    email = address()
    async with session_factory() as db:
        db.add(
            Account(
                profile_id=UUID(profile),
                email=email,
                password_hash=None if google else await asyncio.to_thread(password_hash, PASSWORD),
                google_sub=uuid4().hex if google else None,
                email_verified_at=utc_now() if verified else None,
            )
        )
        await db.commit()
    return UUID(profile), token, email


async def post(client, path, body, headers=None):
    return await client.post(PREFIX + path, json=body, headers=headers)


async def reset_grant(client, email, sender):
    response = await post(client, "/password-reset/request", {"email": email})
    assert response.status_code == 202, response.text
    assert sender.call_args.args[0] == email
    code = sender.call_args.args[1]
    response = await post(client, "/password-reset/verify", {"email": email, "code": code})
    assert response.status_code == 200, response.text
    return response.json()["reset_token"]


async def race(session_factory, owner, *operations):
    """Queue both HTTP transactions behind a real PostgreSQL owner row lock."""
    tasks = []
    try:
        async with session_factory() as blocker:
            await blocker.scalar(
                select(AnonymousProfile.id).where(AnonymousProfile.id == owner).with_for_update()
            )

            async def wait_for_waiters(expected):
                # PostgreSQL exposes the lock waits of these real transactions.
                async with session_factory() as observer:
                    while True:
                        waiting = await observer.scalar(
                            text(
                                "SELECT count(*) FROM pg_stat_activity "
                                "WHERE datname = current_database() "
                                "AND wait_event_type = 'Lock' "
                                "AND query ILIKE '%anonymous_profiles%' "
                                "AND query ILIKE '%FOR UPDATE%'"
                            )
                        )
                        # Clear the statistics snapshot between polls.
                        await observer.rollback()
                        if waiting >= expected:
                            return
                        await asyncio.sleep(0.02)

            for operation in operations:
                tasks.append(asyncio.create_task(operation()))
                await asyncio.wait_for(wait_for_waiters(len(tasks)), timeout=15)
            await blocker.rollback()
        return await asyncio.wait_for(asyncio.gather(*tasks), timeout=30)
    finally:
        for task in tasks:
            if not task.done():
                task.cancel()
        if tasks:
            await asyncio.gather(*tasks, return_exceptions=True)


async def active_count(session_factory, owner):
    async with session_factory() as db:
        return await db.scalar(
            select(func.count())
            .select_from(AnonymousSession)
            .where(AnonymousSession.profile_id == owner, AnonymousSession.revoked_at.is_(None))
        )


async def assert_revoked(client, token):
    result = await client.get("/api/v1/sessions/me", headers=authorization(token))
    assert result.status_code == 401


async def test_reset_grant_is_consumed_once(client, session_factory, email_auth):
    owner, token, email = await seed_account(client, session_factory)
    grant = await reset_grant(client, email, email_auth)
    passwords = [NEW_PASSWORD, "Otra clave distinta 456"]

    async def confirm(password):
        return await post(
            client,
            "/password-reset/confirm",
            {"email": email, "reset_token": grant, "password": password},
        )

    responses = await race(
        session_factory, owner, lambda: confirm(passwords[0]), lambda: confirm(passwords[1])
    )
    assert sorted(r.status_code for r in responses) == [200, 401]
    winner = passwords[next(i for i, r in enumerate(responses) if r.status_code == 200)]
    async with session_factory() as db:
        account = await db.get(Account, owner)
        assert password_matches(winner, account.password_hash)
        assert await db.get(AccountVerificationCode, (owner, account_email.RESET)) is None
    assert await active_count(session_factory, owner) == 0
    await assert_revoked(client, token)


@pytest.mark.parametrize("reset_first", [False, True])
async def test_login_racing_reset(client, session_factory, email_auth, reset_first):
    owner, token, email = await seed_account(client, session_factory)
    grant = await reset_grant(client, email, email_auth)
    login_token = generate_session_token()

    async def login():
        return await post(
            client,
            "/login",
            {
                "email": email,
                "password": PASSWORD,
                "client_session_token": login_token,
            },
        )

    async def reset():
        return await post(
            client,
            "/password-reset/confirm",
            {
                "email": email,
                "reset_token": grant,
                "password": NEW_PASSWORD,
            },
        )

    if reset_first:
        reset_result, login_result = await race(session_factory, owner, reset, login)
    else:
        login_result, reset_result = await race(session_factory, owner, login, reset)
    assert reset_result.status_code == 200, reset_result.text
    assert login_result.status_code == (401 if reset_first else 200)
    await assert_revoked(client, token)
    await assert_revoked(client, login_token)
    assert await active_count(session_factory, owner) == 0
    assert (await login()).status_code == 401
    new_token = generate_session_token()
    assert (
        await post(
            client,
            "/login",
            {
                "email": email,
                "password": NEW_PASSWORD,
                "client_session_token": new_token,
            },
        )
    ).status_code == 200
    assert await active_count(session_factory, owner) == 1


@pytest.mark.parametrize("reset_first", [False, True])
async def test_rotation_racing_reset(client, session_factory, email_auth, reset_first):
    owner, token, email = await seed_account(client, session_factory)
    grant = await reset_grant(client, email, email_auth)
    rotated = generate_session_token()

    async def rotate():
        return await client.post(
            "/api/v1/sessions/me/rotate",
            headers=authorization(token),
            json={"new_session_token": rotated},
        )

    async def reset():
        return await post(
            client,
            "/password-reset/confirm",
            {
                "email": email,
                "reset_token": grant,
                "password": NEW_PASSWORD,
            },
        )

    if reset_first:
        reset_result, rotate_result = await race(session_factory, owner, reset, rotate)
    else:
        rotate_result, reset_result = await race(session_factory, owner, rotate, reset)
    assert reset_result.status_code == 200
    assert rotate_result.status_code == (401 if reset_first else 200)
    await assert_revoked(client, token)
    await assert_revoked(client, rotated)
    assert await active_count(session_factory, owner) == 0


@pytest.mark.parametrize("purpose", ["verify", "reset"])
async def test_code_can_only_be_verified_once(client, session_factory, email_auth, purpose):
    if purpose == "verify":
        profile, token = await create_session(client)
        owner, email = UUID(profile), address()
        headers = authorization(token)
        request_path, confirm_path = "/email-verification/request", "/email-verification/confirm"
    else:
        owner, _, email = await seed_account(client, session_factory)
        headers = None
        request_path, confirm_path = "/password-reset/request", "/password-reset/verify"
    assert (await post(client, request_path, {"email": email}, headers)).status_code == 202
    code = email_auth.call_args.args[1]

    async def confirm():
        return await post(client, confirm_path, {"email": email, "code": code}, headers)

    results = await race(session_factory, owner, confirm, confirm)
    assert sorted(r.status_code for r in results) == [200, 401]
    if purpose == "reset":
        assert sum("reset_token" in r.json() for r in results) == 1


async def quota_count(session_factory, scope, subject):
    async with session_factory() as db:
        bucket = await db.get(RateLimitBucket, (scope, _subject_digest(scope, subject)))
        return bucket.requests if bucket else 0


@pytest_asyncio.fixture
async def google_test_email(client, session_factory):
    owner, _, email = await seed_account(client, session_factory, google=True)
    try:
        yield email
    finally:
        # Remove only this test account before the session-wide Alembic downgrade.
        async with session_factory() as db:
            await db.execute(delete(Account).where(Account.profile_id == owner))
            await db.commit()


async def test_only_eligible_issuance_consumes_global_quota(
    client, session_factory, email_auth, google_test_email
):
    _, _, unverified = await seed_account(client, session_factory, verified=False)
    owner, token, email = await seed_account(client, session_factory)
    path = "/password-reset/request"
    for candidate in (address(), unverified, google_test_email):
        response = await post(client, path, {"email": candidate})
        assert response.status_code == 202
        assert "Si tu cuenta" in response.json()["message"]
    assert await quota_count(session_factory, "email-code-daily", "global") == 0
    email_auth.assert_not_called()
    first = await post(client, path, {"email": email})
    resend = await post(client, path, {"email": email})
    assert first.status_code == resend.status_code == 202
    assert first.json() == resend.json()
    assert await quota_count(session_factory, "email-code-daily", "global") == 1
    assert email_auth.call_count == 1
    assert await quota_count(session_factory, "email-reset-issue", f"email:{email}") == 2
    # Already-verified and mismatched verification requests are not emissions.
    for candidate in (email, address()):
        denied = await post(
            client, "/email-verification/request", {"email": candidate}, authorization(token)
        )
        assert denied.status_code == 409
    assert await quota_count(session_factory, "email-code-daily", "global") == 1
    async with session_factory() as db:
        bucket = await db.get(
            RateLimitBucket, ("email-code-daily", _subject_digest("email-code-daily", "global"))
        )
        bucket.requests = 100
        challenge = await db.get(AccountVerificationCode, (owner, account_email.RESET))
        await db.delete(challenge)
        await db.commit()
    # Exhaustion cannot disclose whether an address exists.
    exhausted = await post(client, path, {"email": email})
    missing = await post(client, path, {"email": address()})
    assert exhausted.status_code == missing.status_code == 202
    assert exhausted.json() == missing.json() == first.json()
    assert "Retry-After" not in exhausted.headers
    assert email_auth.call_count == 1
    assert await quota_count(session_factory, "email-code-daily", "global") == 100
    profile, anonymous = await create_session(client)
    rejected = await post(
        client, "/email-verification/request", {"email": address()}, authorization(anonymous)
    )
    assert rejected.status_code == 429
    assert "Retry-After" in rejected.headers
    async with session_factory() as db:
        assert await db.get(AccountVerificationCode, (UUID(profile), account_email.VERIFY)) is None


async def test_email_and_ip_limits_are_enforced(client, session_factory, email_auth):
    path = "/password-reset/request"
    email = address()
    for _ in range(4):
        assert (await post(client, path, {"email": email})).status_code == 202
    blocked = await post(client, path, {"email": email})
    assert blocked.status_code == 429
    assert blocked.json()["error"]["code"] == "rate_limit_exceeded"
    assert 1 <= int(blocked.headers["Retry-After"]) <= 3600
    for _ in range(8):
        assert (await post(client, path, {"email": address()})).status_code == 202
    blocked_ip = await post(client, path, {"email": address()})
    assert blocked_ip.status_code == 429
    assert blocked_ip.json()["error"]["code"] == "rate_limit_exceeded"
    assert await quota_count(session_factory, "email-code-daily", "global") == 0
    email_auth.assert_not_called()
    # Another purpose has its own independent IP/email counters.
    _, token = await create_session(client)
    accepted = await post(
        client, "/email-verification/request", {"email": email}, authorization(token)
    )
    assert accepted.status_code == 202
    assert await quota_count(session_factory, "email-code-daily", "global") == 1


async def test_concurrent_global_quota_reservation(client, session_factory, email_auth):
    # Preload the shared daily counter to one slot below its limit using the
    # actual limiter, then race two eligible accounts through the HTTP API.
    async with session_factory() as db:
        await enforce_rate_limit(
            db,
            scope="email-code-daily",
            subject="global",
            max_requests=100,
            window_seconds=86_400,
            force=True,
        )
        bucket = await db.get(
            RateLimitBucket, ("email-code-daily", _subject_digest("email-code-daily", "global"))
        )
        bucket.requests = 99
        await db.commit()
    _, first = await create_session(client)
    _, second = await create_session(client)
    results = await asyncio.wait_for(
        asyncio.gather(
            post(client, "/email-verification/request", {"email": address()}, authorization(first)),
            post(
                client, "/email-verification/request", {"email": address()}, authorization(second)
            ),
        ),
        timeout=30,
    )
    assert sorted(r.status_code for r in results) == [202, 429]
    assert email_auth.call_count == 1
    assert await quota_count(session_factory, "email-code-daily", "global") == 100


async def test_confirmation_limits_are_enforced(client, session_factory, email_auth):
    path = "/password-reset/verify"
    email = address()
    for _ in range(20):
        denied = await post(client, path, {"email": email, "code": "123456"})
        assert denied.status_code == 401
    blocked_email = await post(client, path, {"email": email, "code": "123456"})
    assert blocked_email.status_code == 429
    assert 1 <= int(blocked_email.headers["Retry-After"]) <= 3600
    for _ in range(20):
        denied = await post(client, path, {"email": address(), "code": "123456"})
        assert denied.status_code == 401
    blocked_ip = await post(client, path, {"email": address(), "code": "123456"})
    assert blocked_ip.status_code == 429
    assert await quota_count(session_factory, "email-code-daily", "global") == 0
    email_auth.assert_not_called()


async def test_reset_preserves_wellbeing_history(client, session_factory, email_auth):
    owner, token, email = await seed_account(client, session_factory)
    headers = authorization(token)
    consent = await client.post(
        "/api/v1/privacy/consent-events",
        headers=headers,
        json={
            "consent_type": "wellbeing_history",
            "action": "granted",
            "notice_version": settings.wellbeing_notice_version,
            "presented_notice_version": settings.wellbeing_notice_version,
        },
    )
    assert consent.status_code == 201, consent.text
    path = f"/api/v1/wellbeing-check-ins/{uuid4()}"
    recorded = await client.put(
        path,
        headers=headers,
        json={
            "recorded_at": utc_now().isoformat(),
            "consent_event_at": consent.json()["occurred_at"],
            "consent_notice_version": consent.json()["notice_version"],
            "time_zone": "America/Santiago",
            "mood": 4,
            "energy": 2,
        },
    )
    assert recorded.status_code == 201, recorded.text
    grant = await reset_grant(client, email, email_auth)
    result = await post(
        client,
        "/password-reset/confirm",
        {"email": email, "reset_token": grant, "password": NEW_PASSWORD},
    )
    assert result.status_code == 200
    assert (await client.get(path, headers=headers)).status_code == 401
    new_token = generate_session_token()
    login = await post(
        client,
        "/login",
        {"email": email, "password": NEW_PASSWORD, "client_session_token": new_token},
    )
    assert login.status_code == 200
    assert login.json()["profile_id"] == str(owner)
    preserved = await client.get(path, headers=authorization(new_token))
    assert preserved.status_code == 200
    assert preserved.json() == recorded.json()
