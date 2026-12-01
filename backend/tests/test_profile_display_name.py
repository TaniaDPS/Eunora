from app.core.google_auth import GoogleIdentity
from app.core.security import generate_session_token
from app.models import AnonymousProfile
from app.services import accounts
from tests.test_google_accounts import google_body
from tests.test_owner_isolation import owners_client as owners_client


def headers(token):
    return {"Authorization": f"Bearer {token}"}


async def test_name_update_is_authenticated_and_owner_scoped(owners_client):
    h = owners_client
    owner, other = h.owners
    path = "/api/v1/profiles/me/display-name"
    assert (await h.client.put(path, json={"display_name": "Luz"})).status_code == 401
    denied = await h.client.put(path, headers=owner.headers, json={"display_name": "Luz"})
    assert denied.status_code == 403
    assert denied.json()["error"]["code"] == "account_required"
    assert h.store.get(AnonymousProfile, owner.profile_id).display_name is None
    assert (await h.client.get("/api/v1/sessions/me", headers=owner.headers)).json()[
        "display_name"
    ] is None
    registered = await h.client.post(
        "/api/v1/auth/register",
        headers=owner.headers,
        json={"email": "name@example.org", "password": "Clave123"},
    )
    assert registered.status_code == 201, registered.text
    for name in ["  ", "x" * 41]:
        assert (
            await h.client.put(
                path,
                headers=owner.headers,
                json={
                    "display_name": name,
                },
            )
        ).status_code == 422
    result = await h.client.put(
        path,
        headers=owner.headers,
        json={
            "display_name": "  Luz   María  ",
        },
    )
    assert result.status_code == 200, result.text
    assert result.json()["display_name"] == "Luz María"
    assert (await h.client.get("/api/v1/sessions/me", headers=owner.headers)).json()[
        "display_name"
    ] == "Luz María"
    assert (await h.client.get("/api/v1/profiles/me", headers=other.headers)).json()[
        "display_name"
    ] is None


async def test_email_registration_and_login_recover_name(owners_client):
    h = owners_client
    owner = h.owners[0]
    response = await h.client.post(
        "/api/v1/auth/register",
        headers=owner.headers,
        json={
            "email": "test@example.org",
            "password": "Clave123",
            "display_name": "Isabel",
        },
    )
    assert response.status_code == 201, response.text
    token = generate_session_token()
    result = await h.client.post(
        "/api/v1/auth/login",
        json={
            "email": "test@example.org",
            "password": "Clave123",
            "client_session_token": token,
        },
    )
    assert result.status_code == 200, result.text
    assert (await h.client.get("/api/v1/sessions/me", headers=headers(token))).json()[
        "display_name"
    ] == "Isabel"


async def test_google_name_is_initialized_once_and_edits_survive_login(owners_client, monkeypatch):
    h = owners_client
    monkeypatch.setattr(
        accounts,
        "verify_google_id_token",
        lambda _: GoogleIdentity(
            "google-name-sub",
            "google-name@example.org",
            "Nombre Google",
        ),
    )
    body = google_body()
    result = await h.client.post("/api/v1/auth/google", json=body)
    assert result.status_code == 200, result.text
    auth = headers(body["client_session_token"])
    assert (await h.client.get("/api/v1/sessions/me", headers=auth)).json()[
        "display_name"
    ] == "Nombre Google"
    assert (
        await h.client.put(
            "/api/v1/profiles/me/display-name",
            headers=auth,
            json={
                "display_name": "Mi apodo",
            },
        )
    ).status_code == 200
    next_body = {**google_body(), "display_name": "No sobrescribir"}
    result = await h.client.post("/api/v1/auth/google", json=next_body)
    assert result.status_code == 200
    assert (
        await h.client.get(
            "/api/v1/sessions/me", headers=headers(next_body["client_session_token"])
        )
    ).json()["display_name"] == "Mi apodo"


async def test_google_link_keeps_existing_nickname(owners_client, monkeypatch):
    h = owners_client
    owner = h.owners[0]
    denied = await h.client.put(
        "/api/v1/profiles/me/display-name",
        headers=owner.headers,
        json={"display_name": "Apodo existente"},
    )
    assert denied.status_code == 403
    monkeypatch.setattr(
        accounts,
        "verify_google_id_token",
        lambda _: GoogleIdentity(
            "link-sub",
            "link@example.org",
            "Nombre Google",
        ),
    )
    response = await h.client.post(
        "/api/v1/auth/google",
        headers=owner.headers,
        json={**google_body(), "display_name": "Apodo existente"},
    )
    assert response.status_code == 200, response.text
    assert (await h.client.get("/api/v1/sessions/me", headers=owner.headers)).json()[
        "display_name"
    ] == "Apodo existente"


async def test_google_without_bearer_does_not_use_local_nickname(owners_client, monkeypatch):
    h = owners_client
    monkeypatch.setattr(
        accounts,
        "verify_google_id_token",
        lambda _: GoogleIdentity("standalone-sub", "standalone@example.org", "Nombre Google"),
    )
    body = {**google_body(), "display_name": "Apodo de otro perfil"}
    result = await h.client.post("/api/v1/auth/google", json=body)
    assert result.status_code == 200, result.text
    assert (
        await h.client.get("/api/v1/sessions/me", headers=headers(body["client_session_token"]))
    ).json()["display_name"] == "Nombre Google"
