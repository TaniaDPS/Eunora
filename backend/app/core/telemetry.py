from secrets import compare_digest
from time import perf_counter

from fastapi import FastAPI, Request
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    CollectorRegistry,
    Counter,
    Gauge,
    Histogram,
    Info,
    generate_latest,
)
from starlette.responses import Response
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.core.config import settings
from app.core.route_templates import safe_route_template

HTTP_METHODS = frozenset(
    {"GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS", "TRACE", "CONNECT"}
)


class Telemetry:
    def __init__(self, name: str, version: str) -> None:
        self.registry = CollectorRegistry()
        self.requests = Counter(
            "http_requests_total",
            "Total HTTP requests by method, route template and status code.",
            ("method", "route", "status_code"),
            registry=self.registry,
        )
        self.duration = Histogram(
            "http_request_duration_seconds",
            "HTTP request duration in seconds, including response transmission.",
            ("method", "route"),
            buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10),
            registry=self.registry,
        )
        self.in_progress = Gauge(
            "http_requests_in_progress",
            "HTTP requests currently in progress, excluding metrics scrapes.",
            registry=self.registry,
        )
        self.metric_processing = Histogram(
            "usage_metric_processing_seconds",
            "Server processing including database and detection, excluding network transfer.",
            ("strategy",),
            buckets=(0.01, 0.05, 0.1, 0.2, 0.5, 1, 3, 5),
            registry=self.registry,
        )
        self.detection_results = Counter(
            "detection_results_total",
            "New detection decisions; retries do not count again.",
            ("strategy", "outcome"),
            registry=self.registry,
        )
        info = Info("app", "Static application information.", registry=self.registry)
        info.info({"name": name, "version": version})


class TelemetryMiddleware:
    def __init__(self, app: ASGIApp, telemetry: Telemetry) -> None:
        self.app = app
        self.telemetry = telemetry

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http" or scope["path"] == "/metrics":
            await self.app(scope, receive, send)
            return

        method = scope["method"] if scope["method"] in HTTP_METHODS else "OTHER"
        status_code = 500

        async def capture_status(message: Message) -> None:
            nonlocal status_code
            if message["type"] == "http.response.start":
                status_code = message["status"]
            await send(message)

        started = perf_counter()
        self.telemetry.in_progress.inc()
        try:
            await self.app(scope, receive, capture_status)
        finally:
            self.telemetry.in_progress.dec()
            template = safe_route_template(scope)
            self.telemetry.requests.labels(method, template, str(status_code)).inc()
            self.telemetry.duration.labels(method, template).observe(perf_counter() - started)


def install_telemetry(app: FastAPI) -> Telemetry:
    telemetry = Telemetry(app.title, app.version)
    app.state.telemetry = telemetry
    app.add_middleware(TelemetryMiddleware, telemetry=telemetry)

    @app.get("/metrics", include_in_schema=False)
    async def metrics(request: Request) -> Response:
        expected_token = settings.metrics_auth_token.get_secret_value()
        authorization = request.headers.get("authorization", "")

        scheme, separator, provided_token = authorization.partition(" ")

        authorized = (
            len(expected_token) >= 32
            and scheme.lower() == "bearer"
            and bool(separator)
            and compare_digest(provided_token, expected_token)
        )

        if not authorized:
            return Response(
                status_code=404,
                headers={"Cache-Control": "no-store"},
            )

        return Response(
            content=generate_latest(telemetry.registry),
            headers={
                "Content-Type": CONTENT_TYPE_LATEST,
                "Cache-Control": "no-store",
            },
        )

    return telemetry
