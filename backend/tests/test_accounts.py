import pytest
from sqlalchemy import select

from app.core.config import settings
from app.core.security import generate_session_token
from app.models import Account, AnonymousSession
from app.services.accounts import password_hash
from tests.test_owner_isolation import owners_client as owners_client

PASSWORD = "Una clave privada de 16"


@pytest.mark.parametrize(("length", "status"), [(7, 422), (8, 201), (24, 201), (25, 422)])
async def test_registration_password_length_bounds(owners_client, length, status):
    h = owners_client
    response = await h.client.post(
        "/api/v1/auth/register",
        headers=h.owners[0].headers,
        json={"email": "persona@example.org", "password": "x" * length},
    )
    assert response.status_code == status
    assert "x" * length not in response.text
    account = h.store.get(Account, h.owners[0].profile_id)
    assert (account is not None) == (status == 201)


async def test_login_preserves_access_with_legacy_long_password(owners_client):
    h = owners_client
    password = "Una contraseña anterior de más de 24 caracteres"
    h.store.add(
        Account(
            profile_id=h.owners[0].profile_id,
            email="persona@example.org",
            password_hash=password_hash(password),
        )
    )
    h.store.commit()
    response = await h.client.post(
        "/api/v1/auth/login",
        json={
            "email": "persona@example.org",
            "password": password,
            "client_session_token": generate_session_token(),
        },
    )
    assert response.status_code == 200, response.text
    assert response.json()["profile_id"] == str(h.owners[0].profile_id)


async def test_register_links_current_profile_and_never_returns_password(owners_client):
    h = owners_client
    owner, other = h.owners
    body = {"email": "  PERSONA@Example.org ", "password": PASSWORD}
    registered = await h.client.post("/api/v1/auth/register", headers=owner.headers, json=body)
    assert registered.status_code == 201, registered.text
    assert registered.headers["cache-control"] == "no-store"
    assert registered.json() == {
        "profile_id": str(owner.profile_id),
        "email": "persona@example.org",
    }
    stored = h.store.get(Account, owner.profile_id)
    assert stored.password_hash.startswith("scrypt1$")
    assert PASSWORD not in stored.password_hash
    assert (
        await h.client.post("/api/v1/auth/register", headers=owner.headers, json=body)
    ).status_code == 201
    assert (
        await h.client.post("/api/v1/auth/register", headers=other.headers, json=body)
    ).status_code == 409
    assert (await h.client.get("/api/v1/auth/me", headers=other.headers)).status_code == 404
    me = await h.client.get("/api/v1/auth/me", headers=owner.headers)
    assert me.json() == registered.json()


@pytest.mark.parametrize("password", [PASSWORD, "Clave123"])
async def test_login_recovers_same_profile_and_replay_uses_one_session(owners_client, password):
    h = owners_client
    owner = h.owners[0]
    body = {"email": "persona@example.org", "password": password}
    await h.client.post("/api/v1/auth/register", headers=owner.headers, json=body)
    token = generate_session_token()
    request = {**body, "client_session_token": token}
    first = await h.client.post("/api/v1/auth/login", json=request)
    assert first.status_code == 200, first.text
    assert first.json()["profile_id"] == str(owner.profile_id)
    assert first.json()["session_token"] == token
    second = await h.client.post("/api/v1/auth/login", json=request)
    assert first.json() == second.json()
    headers = {"Authorization": f"Bearer {token}"}
    assert (await h.client.get("/api/v1/sessions/me", headers=headers)).json()["id"] == str(
        owner.profile_id
    )
    assert (
        len(
            h.store.scalars(
                select(AnonymousSession).where(AnonymousSession.profile_id == owner.profile_id)
            ).all()
        )
        == 2
    )
    assert (await h.client.delete("/api/v1/sessions/me", headers=headers)).status_code == 204
    assert (await h.client.post("/api/v1/auth/login", json=request)).status_code == 409
    assert (
        await h.client.post(
            "/api/v1/auth/login", json={**request, "client_session_token": generate_session_token()}
        )
    ).status_code == 200


async def test_invalid_credentials_are_generic_and_never_expose_secrets(owners_client, monkeypatch):
    monkeypatch.setattr(settings, "auth_detailed_errors", False)
    monkeypatch.setattr(settings, "email_auth_enabled", False)
    h = owners_client
    body = {"email": "persona@example.org", "password": PASSWORD}
    await h.client.post("/api/v1/auth/register", headers=h.owners[0].headers, json=body)
    wrong = await h.client.post(
        "/api/v1/auth/login",
        json={
            **body,
            "password": "Otra clave incorrecta",
            "client_session_token": generate_session_token(),
        },
    )
    absent = await h.client.post(
        "/api/v1/auth/login",
        json={
            **body,
            "email": "nadie@example.org",
            "client_session_token": generate_session_token(),
        },
    )
    assert wrong.status_code == absent.status_code == 401
    assert wrong.json() == absent.json()
    assert PASSWORD not in wrong.text
    invalid = await h.client.post(
        "/api/v1/auth/register",
        headers=h.owners[0].headers,
        json={"email": "bad", "password": "S3c!rt"},
    )
    assert invalid.status_code == 422
    assert "S3c!rt" not in invalid.text


async def test_profile_deletion_cascades_account_and_export_excludes_hash(owners_client):
    h = owners_client
    h.db.bind = h.store.bind
    owner = h.owners[0]
    registered = await h.client.post(
        "/api/v1/auth/register",
        headers=owner.headers,
        json={"email": "persona@example.org", "password": PASSWORD},
    )
    assert registered.status_code == 201, registered.text
    exported = await h.client.get("/api/v1/profiles/me/export", headers=owner.headers)
    assert exported.status_code == 200, exported.text
    assert exported.json()["data"]["account"][0]["email"] == "persona@example.org"
    assert "password_hash" not in exported.text and PASSWORD not in exported.text
    deleted = await h.client.delete("/api/v1/profiles/me", headers=owner.headers)
    assert deleted.status_code == 200, deleted.text
    h.store.expire_all()
    assert h.store.scalar(select(Account).where(Account.profile_id == owner.profile_id)) is None
