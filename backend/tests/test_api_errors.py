import httpx
import pytest
from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from pydantic import BaseModel
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.core.errors import (
    AuthenticationError,
    app_error_handler,
    http_exception_handler,
    validation_error_handler,
)


@pytest.mark.asyncio
async def test_401_includes_www_authenticate_header() -> None:
    test_app = FastAPI()
    test_app.add_exception_handler(AuthenticationError, app_error_handler)

    @test_app.get("/protected")
    async def protected() -> None:
        raise AuthenticationError()

    transport = httpx.ASGITransport(app=test_app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.get("/protected")

    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    assert response.json() == {
        "error": {
            "code": "unauthorized",
            "message": "A valid anonymous session is required",
        }
    }


@pytest.mark.asyncio
async def test_405_preserves_allow_header() -> None:
    test_app = FastAPI()
    test_app.add_exception_handler(StarletteHTTPException, http_exception_handler)

    @test_app.get("/health")
    async def health() -> dict[str, str]:
        return {"status": "ok"}

    transport = httpx.ASGITransport(app=test_app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.post("/health")

    assert response.status_code == 405
    assert response.headers["Allow"] == "GET"
    assert response.json() == {
        "error": {
            "code": "method_not_allowed",
            "message": "The HTTP method is not allowed for this route",
        }
    }


class ValidationPayload(BaseModel):
    age: int


@pytest.mark.asyncio
async def test_422_does_not_expose_submitted_value() -> None:
    test_app = FastAPI()
    test_app.add_exception_handler(RequestValidationError, validation_error_handler)

    @test_app.post("/validate")
    async def validate(payload: ValidationPayload) -> dict[str, int]:
        return {"age": payload.age}

    secret_value = "SECRET_USER_VALUE"

    transport = httpx.ASGITransport(app=test_app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.post(
            "/validate",
            json={"age": secret_value},
        )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    assert secret_value not in response.text
