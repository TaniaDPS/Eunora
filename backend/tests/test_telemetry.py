import asyncio
import logging
from collections.abc import AsyncIterator
from uuid import UUID, uuid4

import httpx
import pytest
from fastapi import FastAPI, HTTPException, Request
from prometheus_client import CONTENT_TYPE_LATEST
from prometheus_client.parser import text_string_to_metric_families
from pydantic import SecretStr
from starlette.responses import StreamingResponse

from app.core.config import settings
from app.core.errors import unhandled_exception_handler
from app.core.logging import REQUEST_ID_PATTERN, SafeRequestLoggingMiddleware
from app.core.telemetry import install_telemetry
from app.main import app as production_app

TEST_METRICS_TOKEN = "unit-test-metrics-token-exclusively-for-pytest-123456"


@pytest.fixture(autouse=True)
def configure_metrics_auth(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(
        settings,
        "metrics_auth_token",
        SecretStr(TEST_METRICS_TOKEN),
    )


async def scrape_metrics(client: httpx.AsyncClient) -> httpx.Response:
    return await client.get(
        "/metrics",
        headers={
            "Authorization": f"Bearer {TEST_METRICS_TOKEN}",
        },
    )


@pytest.fixture
def app() -> FastAPI:
    test_app = FastAPI(title="Telemetry test API", version="0.1.0")
    install_telemetry(test_app)
    test_app.add_middleware(SafeRequestLoggingMiddleware)
    test_app.add_exception_handler(Exception, unhandled_exception_handler)

    @test_app.get("/ok")
    async def ok() -> dict[str, str]:
        return {"status": "ok"}

    @test_app.get("/error/{status_code}")
    async def error(status_code: int) -> None:
        raise HTTPException(status_code)

    @test_app.get("/boom")
    async def boom() -> None:
        raise RuntimeError("PRIVATE_EXCEPTION_TEXT")

    @test_app.post("/api/v1/intentions/{intention_id}")
    async def intention(intention_id: UUID, request: Request) -> dict[str, str]:
        await request.json()
        return {"private": "PRIVATE_RESPONSE_TEXT"}

    return test_app


@pytest.fixture
async def client(app: FastAPI) -> AsyncIterator[httpx.AsyncClient]:
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app, raise_app_exceptions=False), base_url="http://test"
    ) as test_client:
        yield test_client


def sample(text: str, name: str, labels: dict[str, str] | None = None) -> float:
    values = [
        item.value
        for family in text_string_to_metric_families(text)
        for item in family.samples
        if item.name == name and item.labels == (labels or {})
    ]
    assert len(values) <= 1
    return values[0] if values else 0


async def test_metrics_exposition_and_static_app_information(
    client: httpx.AsyncClient,
) -> None:
    response = await scrape_metrics(client)

    assert response.status_code == 200
    assert response.headers["content-type"] == CONTENT_TYPE_LATEST
    assert response.text.startswith("# HELP ")

    families = {
        family.name: family.type for family in text_string_to_metric_families(response.text)
    }

    assert families == {
        "http_requests": "counter",
        "http_request_duration_seconds": "histogram",
        "http_requests_in_progress": "gauge",
        "app_info": "gauge",
        "usage_metric_processing_seconds": "histogram",
        "detection_results": "counter",
    }

    assert (
        sample(
            response.text,
            "app_info",
            {"name": "Telemetry test API", "version": "0.1.0"},
        )
        == 1
    )

    assert sample(response.text, "http_requests_in_progress") == 0


async def test_counter_increases_and_metrics_does_not_count_itself(
    client: httpx.AsyncClient,
) -> None:
    initial = (await scrape_metrics(client)).text
    assert (await scrape_metrics(client)).text == initial
    labels = {"method": "GET", "route": "/ok", "status_code": "200"}
    assert sample(initial, "http_requests_total", labels) == 0

    for count in (1, 2):
        assert (await client.get("/ok")).status_code == 200
        response = await scrape_metrics(client)
        assert sample(response.text, "http_requests_total", labels) == count
        assert 'route="/metrics"' not in response.text
        assert (await scrape_metrics(client)).text == response.text


@pytest.mark.parametrize("status_code", [400, 401, 404, 422, 500, 503])
async def test_counter_distinguishes_success_and_http_errors(
    client: httpx.AsyncClient, status_code: int
) -> None:
    await client.get("/ok")
    response = await client.get(f"/error/{status_code}")
    assert response.status_code == status_code
    text = (await scrape_metrics(client)).text

    assert (
        sample(text, "http_requests_total", {"method": "GET", "route": "/ok", "status_code": "200"})
        == 1
    )
    assert (
        sample(
            text,
            "http_requests_total",
            {"method": "GET", "route": "/error/{status_code}", "status_code": str(status_code)},
        )
        == 1
    )
    assert sample(text, "http_requests_in_progress") == 0


async def test_duration_uses_seconds_and_api_buckets(
    client: httpx.AsyncClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    times = iter((100.0, 100.125))
    monkeypatch.setattr("app.core.telemetry.perf_counter", lambda: next(times))
    await client.get("/ok")
    text = (await scrape_metrics(client)).text
    labels = {"method": "GET", "route": "/ok"}

    assert sample(text, "http_request_duration_seconds_count", labels) == 1
    assert sample(text, "http_request_duration_seconds_sum", labels) == 0.125
    for bound, expected in (("0.1", 0), ("0.25", 1), ("10.0", 1), ("+Inf", 1)):
        assert (
            sample(text, "http_request_duration_seconds_bucket", labels | {"le": bound}) == expected
        )


async def test_metrics_is_hidden_from_openapi_and_integrated_in_production(
    client: httpx.AsyncClient,
) -> None:
    schema = (await client.get("/openapi.json")).json()
    assert "/metrics" not in schema["paths"]
    assert "/metrics" not in production_app.openapi()["paths"]

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=production_app), base_url="http://test"
    ) as production_client:
        before = (await scrape_metrics(production_client)).text
        labels = {"method": "GET", "route": "/api/v1/health", "status_code": "200"}
        health = await production_client.get("/api/v1/health")
        after = await scrape_metrics(production_client)

    assert health.status_code == 200
    assert health.json() == {"status": "ok"}
    assert REQUEST_ID_PATTERN.fullmatch(health.headers["X-Request-ID"])
    assert after.status_code == 200
    assert after.headers["content-type"] == CONTENT_TYPE_LATEST
    assert (
        sample(after.text, "http_requests_total", labels)
        == sample(before, "http_requests_total", labels) + 1
    )


async def test_route_templates_and_sensitive_values_are_not_exposed(
    client: httpx.AsyncClient,
) -> None:
    identifiers = {
        name: str(uuid4())
        for name in (
            "profile_id",
            "session_id",
            "intention_id",
            "intervention_id",
            "client_metric_id",
        )
    }
    secrets = [
        *identifiers.values(),
        "PRIVATE_BEARER_TOKEN",
        "PRIVATE_QUERY",
        "PRIVATE_BODY",
        "private@example.test",
        "private-request-id",
        "PRIVATE_RESPONSE_TEXT",
    ]
    response = await client.post(
        f"/api/v1/intentions/{identifiers['intention_id']}?private=PRIVATE_QUERY",
        headers={
            "Authorization": "Bearer PRIVATE_BEARER_TOKEN",
            "X-Request-ID": "private-request-id",
        },
        json=identifiers | {"text": "PRIVATE_BODY", "email": "private@example.test"},
    )
    assert response.status_code == 200
    text = (await scrape_metrics(client)).text

    assert (
        sample(
            text,
            "http_requests_total",
            {"method": "POST", "route": "/api/v1/intentions/{intention_id}", "status_code": "200"},
        )
        == 1
    )
    for secret in secrets:
        assert secret not in text
    for family in text_string_to_metric_families(text):
        for item in family.samples:
            assert set(item.labels) <= {
                "method",
                "route",
                "status_code",
                "le",
                "name",
                "version",
                "strategy",
                "outcome",
            }


async def test_unmatched_paths_use_one_stable_label(client: httpx.AsyncClient) -> None:
    paths = [f"/missing/{uuid4()}", "/private@example.test", "/PRIVATE_PATH"]
    for path in paths:
        assert (await client.get(path)).status_code == 404
    text = (await scrape_metrics(client)).text

    assert sample(
        text, "http_requests_total", {"method": "GET", "route": "unmatched", "status_code": "404"}
    ) == len(paths)
    for path in paths:
        assert path not in text


async def test_unrecognized_methods_have_bounded_cardinality(client: httpx.AsyncClient) -> None:
    for method in ("PRIVATE_METHOD_ONE", "PRIVATE_METHOD_TWO"):
        assert (await client.request(method, "/ok")).status_code == 405
    text = (await scrape_metrics(client)).text
    assert (
        sample(
            text, "http_requests_total", {"method": "OTHER", "route": "/ok", "status_code": "405"}
        )
        == 2
    )
    assert "PRIVATE_METHOD" not in text


async def test_registries_are_isolated_between_apps(app: FastAPI) -> None:
    other_app = FastAPI(title="Other API", version="2.0")
    install_telemetry(other_app)
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as first:
        await first.get("/ok")
        first_text = (await scrape_metrics(first)).text
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=other_app), base_url="http://test"
    ) as second:
        second_text = (await scrape_metrics(second)).text

    assert 'route="/ok"' in first_text
    assert 'route="/ok"' not in second_text
    assert sample(second_text, "http_requests_in_progress") == 0
    assert sample(second_text, "app_info", {"name": "Other API", "version": "2.0"}) == 1


@pytest.mark.parametrize("request_id", [None, "telemetry-request-123", "invalid/request/id"])
async def test_logging_and_request_id_still_work(
    client: httpx.AsyncClient, caplog: pytest.LogCaptureFixture, request_id: str | None
) -> None:
    caplog.set_level(logging.INFO, logger="app.requests")
    response = await client.get("/ok", headers={"X-Request-ID": request_id} if request_id else {})
    actual_id = response.headers["X-Request-ID"]
    assert REQUEST_ID_PATTERN.fullmatch(actual_id)
    if request_id == "telemetry-request-123":
        assert actual_id == request_id
    else:
        assert actual_id != request_id
    assert any(
        "request_completed method=GET path=/ok status=200" in record.getMessage()
        and f"request_id={actual_id}" in record.getMessage()
        for record in caplog.records
    )
    assert actual_id not in (await scrape_metrics(client)).text


async def test_unhandled_error_is_counted_and_preserves_error_contract_and_logging(
    client: httpx.AsyncClient, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.ERROR, logger="app.requests")
    response = await client.get("/boom", headers={"X-Request-ID": "failure-request-123"})
    assert response.status_code == 500
    assert response.headers["X-Request-ID"] == "failure-request-123"
    assert response.json() == {
        "error": {
            "code": "internal_server_error",
            "message": "An unexpected internal error occurred",
        }
    }
    assert any(
        "request_failed method=GET path=/boom" in record.getMessage() for record in caplog.records
    )
    text = (await scrape_metrics(client)).text
    assert sample(text, "http_requests_in_progress") == 0
    assert (
        sample(
            text, "http_requests_total", {"method": "GET", "route": "/boom", "status_code": "500"}
        )
        == 1
    )
    assert (
        sample(text, "http_request_duration_seconds_count", {"method": "GET", "route": "/boom"})
        == 1
    )
    assert "PRIVATE_EXCEPTION_TEXT" not in text
    assert "failure-request-123" not in text


async def test_unhandled_exceptions_propagate_and_gauge_is_clean(app: FastAPI) -> None:
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        with pytest.raises(RuntimeError, match="PRIVATE_EXCEPTION_TEXT"):
            await client.get("/boom")
        text = (await scrape_metrics(client)).text
    assert sample(text, "http_requests_in_progress") == 0
    assert (
        sample(
            text, "http_requests_total", {"method": "GET", "route": "/boom", "status_code": "500"}
        )
        == 1
    )


async def test_concurrent_requests_are_in_progress_until_stream_finishes(app: FastAPI) -> None:
    started = [asyncio.Event(), asyncio.Event()]
    release = asyncio.Event()

    @app.get("/stream/{number}")
    async def stream(number: int) -> StreamingResponse:
        async def chunks() -> AsyncIterator[bytes]:
            yield b"first"
            started[number].set()
            await release.wait()
            yield b"last"

        return StreamingResponse(chunks())

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        pending = [asyncio.create_task(client.get(f"/stream/{number}")) for number in range(2)]
        try:
            await asyncio.wait_for(asyncio.gather(*(event.wait() for event in started)), timeout=5)
            text = (await scrape_metrics(client)).text
            assert sample(text, "http_requests_in_progress") == 2
            assert (
                sample(
                    text,
                    "http_request_duration_seconds_count",
                    {"method": "GET", "route": "/stream/{number}"},
                )
                == 0
            )
        finally:
            release.set()
            responses = await asyncio.gather(*pending)
        assert all(response.text == "firstlast" for response in responses)
        text = (await scrape_metrics(client)).text
    assert sample(text, "http_requests_in_progress") == 0
    assert (
        sample(
            text,
            "http_request_duration_seconds_count",
            {"method": "GET", "route": "/stream/{number}"},
        )
        == 2
    )


async def test_cancellation_does_not_leave_gauge_incremented(app: FastAPI) -> None:
    started = asyncio.Event()

    @app.get("/cancel")
    async def cancel() -> None:
        started.set()
        await asyncio.Event().wait()

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        pending = asyncio.create_task(client.get("/cancel"))
        try:
            await asyncio.wait_for(started.wait(), timeout=5)
            assert sample((await scrape_metrics(client)).text, "http_requests_in_progress") == 1
        finally:
            pending.cancel()
            with pytest.raises(asyncio.CancelledError):
                await pending
        assert sample((await scrape_metrics(client)).text, "http_requests_in_progress") == 0


async def test_host_header_cannot_poison_logged_path(
    client: httpx.AsyncClient,
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.INFO, logger="app.requests")

    response = await client.get(
        "/ok",
        headers={"Host": "attacker.example/forged-path"},
    )

    assert response.status_code == 200

    completed_logs = [
        record.getMessage()
        for record in caplog.records
        if "request_completed" in record.getMessage()
    ]

    assert any("method=GET path=/ok status=200" in message for message in completed_logs)

    assert all("forged-path" not in message for message in completed_logs)


async def test_logging_uses_route_template_without_dynamic_identifiers(
    client: httpx.AsyncClient,
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.INFO, logger="app.requests")

    intention_id = uuid4()

    response = await client.post(
        f"/api/v1/intentions/{intention_id}",
        json={"test": "value"},
    )

    assert response.status_code == 200

    completed_logs = [
        record.getMessage()
        for record in caplog.records
        if "request_completed" in record.getMessage()
    ]

    assert any("path=/api/v1/intentions/{intention_id}" in message for message in completed_logs)

    assert all(str(intention_id) not in message for message in completed_logs)


async def test_production_logging_uses_effective_prefixed_route(
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.INFO, logger="app.requests")

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=production_app),
        base_url="http://test",
    ) as client:
        response = await client.get("/api/v1/health")

    assert response.status_code == 200

    assert any(
        "request_completed method=GET path=/api/v1/health status=200" in record.getMessage()
        for record in caplog.records
    )


@pytest.mark.parametrize(
    "headers",
    [
        {},
        {"Authorization": "Bearer invalid-token"},
        {"Authorization": "Basic invalid-token"},
        {"Authorization": f"Bearer {TEST_METRICS_TOKEN}changed"},
    ],
)
async def test_metrics_rejects_unauthorized_requests(
    client: httpx.AsyncClient,
    headers: dict[str, str],
) -> None:
    response = await client.get("/metrics", headers=headers)

    assert response.status_code == 404
    assert response.text == ""
    assert response.headers["Cache-Control"] == "no-store"
    assert "http_requests_total" not in response.text


async def test_metrics_with_valid_token(
    client: httpx.AsyncClient,
) -> None:
    response = await scrape_metrics(client)

    assert response.status_code == 200
    assert response.headers["content-type"] == CONTENT_TYPE_LATEST
    assert response.headers["Cache-Control"] == "no-store"
    assert "http_requests_total" in response.text


async def test_metrics_disabled_without_configured_secret(
    client: httpx.AsyncClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        settings,
        "metrics_auth_token",
        SecretStr(""),
    )

    response = await client.get(
        "/metrics",
        headers={
            "Authorization": f"Bearer {TEST_METRICS_TOKEN}",
        },
    )

    assert response.status_code == 404
    assert response.text == ""


async def test_production_metrics_reject_unauthorized_access() -> None:
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=production_app),
        base_url="http://test",
    ) as client:
        response = await client.get("/metrics")

    assert response.status_code == 404
    assert "http_requests_total" not in response.text


async def test_metrics_scrape_does_not_count_itself(
    client: httpx.AsyncClient,
) -> None:
    before = (await scrape_metrics(client)).text

    for _ in range(3):
        assert (await scrape_metrics(client)).status_code == 200

    after = (await scrape_metrics(client)).text

    assert after == before
    assert 'route="/metrics"' not in after
