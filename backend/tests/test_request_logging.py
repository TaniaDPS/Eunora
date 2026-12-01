import logging

import httpx
import pytest
from fastapi import FastAPI

from app.core.errors import unhandled_exception_handler
from app.core.logging import REQUEST_ID_PATTERN, SafeRequestLoggingMiddleware


@pytest.mark.asyncio
async def test_unhandled_error_logs_request_failed_and_preserves_request_id(
    caplog: pytest.LogCaptureFixture,
) -> None:
    test_app = FastAPI()
    test_app.add_middleware(SafeRequestLoggingMiddleware)
    test_app.add_exception_handler(Exception, unhandled_exception_handler)

    @test_app.get("/boom")
    async def boom() -> None:
        raise RuntimeError("SECRET_INTERNAL_DETAIL")

    transport = httpx.ASGITransport(
        app=test_app,
        raise_app_exceptions=False,
    )

    caplog.set_level(logging.ERROR)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.get(
            "/boom",
            headers={"X-Request-ID": "prueba-123"},
        )

    assert response.status_code == 500
    assert response.headers["X-Request-ID"] == "prueba-123"

    assert response.json() == {
        "error": {
            "code": "internal_server_error",
            "message": "An unexpected internal error occurred",
        }
    }

    assert "SECRET_INTERNAL_DETAIL" not in response.text

    messages = [record.getMessage() for record in caplog.records]

    assert any(
        "request_failed" in message
        and "method=GET" in message
        and "path=/boom" in message
        and "request_id=prueba-123" in message
        for message in messages
    )

    assert any(
        "Unhandled application error request_id=prueba-123" in message for message in messages
    )


@pytest.mark.asyncio
async def test_request_id_is_generated_when_missing() -> None:
    test_app = FastAPI()
    test_app.add_middleware(SafeRequestLoggingMiddleware)

    @test_app.get("/test")
    async def test_route() -> dict[str, str]:
        return {"status": "ok"}

    transport = httpx.ASGITransport(app=test_app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.get("/test")

    request_id = response.headers["X-Request-ID"]

    assert request_id
    assert REQUEST_ID_PATTERN.fullmatch(request_id)


@pytest.mark.asyncio
async def test_invalid_request_id_is_replaced() -> None:
    test_app = FastAPI()
    test_app.add_middleware(SafeRequestLoggingMiddleware)

    @test_app.get("/test")
    async def test_route() -> dict[str, str]:
        return {"status": "ok"}

    invalid_request_id = "valor/con/barra"

    transport = httpx.ASGITransport(app=test_app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.get(
            "/test",
            headers={"X-Request-ID": invalid_request_id},
        )

    generated_request_id = response.headers["X-Request-ID"]

    assert generated_request_id != invalid_request_id
    assert REQUEST_ID_PATTERN.fullmatch(generated_request_id)


@pytest.mark.asyncio
async def test_request_id_longer_than_64_characters_is_replaced() -> None:
    test_app = FastAPI()
    test_app.add_middleware(SafeRequestLoggingMiddleware)

    @test_app.get("/test")
    async def test_route() -> dict[str, str]:
        return {"status": "ok"}

    invalid_request_id = "a" * 65

    transport = httpx.ASGITransport(app=test_app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.get(
            "/test",
            headers={"X-Request-ID": invalid_request_id},
        )

    generated_request_id = response.headers["X-Request-ID"]

    assert generated_request_id != invalid_request_id
    assert REQUEST_ID_PATTERN.fullmatch(generated_request_id)


@pytest.mark.asyncio
async def test_request_logs_do_not_expose_sensitive_data(
    caplog: pytest.LogCaptureFixture,
) -> None:
    test_app = FastAPI()
    test_app.add_middleware(SafeRequestLoggingMiddleware)

    @test_app.post("/test")
    async def test_route() -> dict[str, str]:
        return {"status": "ok"}

    secret_body = "SECRET_BODY_VALUE"
    secret_token = "SECRET_BEARER_TOKEN"
    secret_query = "SECRET_QUERY_VALUE"

    caplog.set_level(
        logging.INFO,
        logger="app.requests",
    )

    transport = httpx.ASGITransport(app=test_app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.post(
            f"/test?private={secret_query}",
            headers={
                "Authorization": f"Bearer {secret_token}",
            },
            json={
                "private": secret_body,
            },
        )

    assert response.status_code == 200

    log_output = "\n".join(record.getMessage() for record in caplog.records)

    assert "method=POST" in log_output
    assert "path=/test" in log_output

    assert secret_body not in log_output
    assert secret_token not in log_output
    assert secret_query not in log_output
    assert "Authorization" not in log_output
