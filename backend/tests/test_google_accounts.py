import pytest
from sqlalchemy import select

from app.core.errors import AppError
from app.core.google_auth import GoogleIdentity, verify_google_id_token
from app.core.security import generate_session_token
from app.models import Account, AnonymousProfile, AnonymousSession
from app.services import accounts
from tests.test_owner_isolation import owners_client as owners_client


def google_body(token=None):
    return {
        "id_token": "fake-test-token",
        "client_session_token": token or generate_session_token(),
        "privacy_notice_acknowledged": True,
        "privacy_notice_version": "privacy-v1",
    }


def mock_google(monkeypatch, sub="google-sub-1", email="google@example.org"):
    monkeypatch.setattr(accounts, "verify_google_id_token", lambda _: GoogleIdentity(sub, email))


async def test_google_creates_and_recovers_one_profile(owners_client, monkeypatch):
    h = owners_client
    mock_google(monkeypatch)
    body = google_body()
    first = await h.client.post("/api/v1/auth/google", json=body)
    assert first.status_code == 200, first.text
    assert first.json()["created"] is True
    assert first.json()["session_token"] == body["client_session_token"]
    assert first.headers["cache-control"] == "no-store"
    replay = await h.client.post("/api/v1/auth/google", json=body)
    assert replay.status_code == 200, replay.text
    assert replay.json()["profile_id"] == first.json()["profile_id"]
    assert replay.json()["created"] is False
    another = await h.client.post("/api/v1/auth/google", json=google_body())
    assert another.json()["profile_id"] == first.json()["profile_id"]
    stored = h.store.scalar(select(Account).where(Account.google_sub == "google-sub-1"))
    assert stored.password_hash is None
    assert (
        len(
            h.store.scalars(
                select(AnonymousSession).where(AnonymousSession.profile_id == stored.profile_id)
            ).all()
        )
        == 2
    )
    me = await h.client.get(
        "/api/v1/auth/me", headers={"Authorization": f"Bearer {body['client_session_token']}"}
    )
    assert me.json() == {"profile_id": first.json()["profile_id"], "email": "google@example.org"}
    assert "google_sub" not in first.text and "fake-test-token" not in first.text
    invalid = await h.client.post(
        "/api/v1/auth/login",
        json={
            "email": "google@example.org",
            "password": "not-a-password",
            "client_session_token": generate_session_token(),
        },
    )
    assert invalid.status_code == 401


async def test_google_links_current_profile_without_merging_others(owners_client, monkeypatch):
    h = owners_client
    mock_google(monkeypatch)
    owner, other = h.owners
    response = await h.client.post("/api/v1/auth/google", headers=owner.headers, json=google_body())
    assert response.status_code == 200, response.text
    assert response.json()["profile_id"] == str(owner.profile_id)
    conflict = await h.client.post("/api/v1/auth/google", headers=other.headers, json=google_body())
    assert conflict.status_code == 409
    assert h.store.get(Account, other.profile_id) is None


async def test_google_does_not_claim_existing_email_account(owners_client, monkeypatch):
    h = owners_client
    owner = h.owners[0]
    registration = await h.client.post(
        "/api/v1/auth/register",
        headers=owner.headers,
        json={
            "email": "google@example.org",
            "password": "Clave123",
        },
    )
    assert registration.status_code == 201
    mock_google(monkeypatch)
    response = await h.client.post("/api/v1/auth/google", json=google_body())
    assert response.status_code == 409
    stored = h.store.get(Account, owner.profile_id)
    assert stored.google_sub is None
    assert stored.password_hash is not None


async def test_google_invalid_token_creates_no_profile(owners_client, monkeypatch):
    h = owners_client
    before = len(h.store.scalars(select(AnonymousProfile)).all())

    def invalid(_):
        raise AppError(401, "invalid_google_token", "No pudimos verificar tu cuenta de Google.")

    monkeypatch.setattr(accounts, "verify_google_id_token", invalid)
    response = await h.client.post("/api/v1/auth/google", json=google_body())
    assert response.status_code == 401
    assert len(h.store.scalars(select(AnonymousProfile)).all()) == before
    assert not h.store.scalars(select(Account)).all()
    assert "fake-test-token" not in response.text


def test_google_disabled_without_client_id(monkeypatch):
    from app.core.config import settings

    monkeypatch.setattr(settings, "google_client_id", "")
    with pytest.raises(AppError) as error:
        verify_google_id_token("fake-test-token")
    assert error.value.status_code == 503


@pytest.mark.parametrize("verified", [False, None, "true"])
def test_google_requires_boolean_verified_email(monkeypatch, verified):
    sdk = pytest.importorskip("google.oauth2.id_token")
    from app.core.config import settings

    monkeypatch.setattr(settings, "google_client_id", "test-client.apps.googleusercontent.com")
    monkeypatch.setattr(
        sdk,
        "verify_oauth2_token",
        lambda *args, **kwargs: {
            "sub": "subject",
            "email": "persona@example.org",
            "email_verified": verified,
        },
    )
    with pytest.raises(AppError) as error:
        verify_google_id_token("fake-test-token")
    assert error.value.status_code == 401


def test_google_verifier_uses_configured_audience(monkeypatch):
    sdk = pytest.importorskip("google.oauth2.id_token")
    from app.core.config import settings

    client_id = "test-client.apps.googleusercontent.com"
    monkeypatch.setattr(settings, "google_client_id", client_id)

    def verify(token, request, audience):
        assert token == "fake-test-token"
        assert audience == client_id
        return {"sub": "subject", "email": "Persona@Example.org", "email_verified": True}

    monkeypatch.setattr(sdk, "verify_oauth2_token", verify)
    assert verify_google_id_token("fake-test-token") == GoogleIdentity(
        "subject", "persona@example.org"
    )
