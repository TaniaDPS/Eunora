import httpx
import pytest
from sqlalchemy.exc import SQLAlchemyError
from uvicorn.middleware.proxy_headers import ProxyHeadersMiddleware

from app.db.session import get_db
from app.main import app


class FakeDatabase:
    def __init__(
        self,
        revision: str | None = None,
        error: Exception | None = None,
    ) -> None:
        self.revision = revision
        self.error = error

    async def scalar(self, _statement: object) -> str | None:
        if self.error is not None:
            raise self.error

        return self.revision


@pytest.mark.asyncio
async def test_health() -> None:
    transport = httpx.ASGITransport(app=app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.get("/api/v1/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


@pytest.mark.parametrize(
    ("peer", "expected_scheme"),
    [("100.64.0.4", "https"), ("100.64.0.14", "https"), ("192.0.2.1", "http")],
)
@pytest.mark.asyncio
async def test_health_redirect_respects_trusted_proxy_network(
    peer: str, expected_scheme: str
) -> None:
    transport = httpx.ASGITransport(
        app=ProxyHeadersMiddleware(app, trusted_hosts="100.64.0.0/10,127.0.0.1"),
        client=(peer, 12345),
    )
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        response = await client.get("/api/v1/health/", headers={"X-Forwarded-Proto": "https"})

    assert response.status_code == 307
    assert response.headers["location"] == f"{expected_scheme}://test/api/v1/health"


@pytest.mark.asyncio
async def test_ready_when_database_revision_matches() -> None:
    from app.core.config import settings

    fake_db = FakeDatabase(
        revision=settings.expected_db_revision,
    )

    async def override_get_db():
        yield fake_db

    app.dependency_overrides[get_db] = override_get_db

    try:
        transport = httpx.ASGITransport(app=app)

        async with httpx.AsyncClient(
            transport=transport,
            base_url="http://test",
        ) as client:
            response = await client.get("/api/v1/ready")
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert response.json() == {"status": "ready"}


@pytest.mark.asyncio
async def test_ready_when_database_is_unavailable() -> None:
    fake_db = FakeDatabase(
        error=SQLAlchemyError("SECRET_DATABASE_DETAIL"),
    )

    async def override_get_db():
        yield fake_db

    app.dependency_overrides[get_db] = override_get_db

    try:
        transport = httpx.ASGITransport(app=app)

        async with httpx.AsyncClient(
            transport=transport,
            base_url="http://test",
        ) as client:
            response = await client.get("/api/v1/ready")
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 503
    assert response.json() == {
        "error": {
            "code": "database_not_ready",
            "message": "Database is not ready",
        }
    }

    assert "SECRET_DATABASE_DETAIL" not in response.text


@pytest.mark.asyncio
@pytest.mark.parametrize("revision", ["incorrect_revision", "20260829_0001", "20260829_0002", None])
async def test_ready_when_database_revision_mismatches(revision) -> None:
    fake_db = FakeDatabase(
        revision=revision,
    )

    async def override_get_db():
        yield fake_db

    app.dependency_overrides[get_db] = override_get_db

    try:
        transport = httpx.ASGITransport(app=app)

        async with httpx.AsyncClient(
            transport=transport,
            base_url="http://test",
        ) as client:
            response = await client.get("/api/v1/ready")
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 503
    assert response.json() == {
        "error": {
            "code": "database_revision_mismatch",
            "message": "Database migrations are not at the required revision",
        }
    }
