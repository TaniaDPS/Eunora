import logging
import re
from time import perf_counter
from uuid import uuid4

from fastapi import Request
from starlette.middleware.base import BaseHTTPMiddleware, RequestResponseEndpoint
from starlette.responses import Response

from app.core.route_templates import safe_route_template

logger = logging.getLogger("app.requests")
REQUEST_ID_PATTERN = re.compile(r"^[A-Za-z0-9._-]{1,64}$")


def _safe_log_path(request: Request) -> str:
    """Return the effective route template without exposing URL data."""
    return safe_route_template(request.scope)


class SafeRequestLoggingMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next: RequestResponseEndpoint) -> Response:
        client_request_id = request.headers.get("X-Request-ID")

        if client_request_id and REQUEST_ID_PATTERN.fullmatch(client_request_id):
            request_id = client_request_id
        else:
            request_id = str(uuid4())

        request.state.request_id = request_id

        started = perf_counter()
        try:
            response = await call_next(request)
        except Exception:
            duration_ms = round((perf_counter() - started) * 1000, 2)

            logger.error(
                "request_failed method=%s path=%s duration_ms=%s request_id=%s",
                request.method,
                _safe_log_path(request),
                duration_ms,
                request_id,
            )

            raise

        duration_ms = round((perf_counter() - started) * 1000, 2)

        logger.info(
            "request_completed method=%s path=%s status=%s duration_ms=%s request_id=%s",
            request.method,
            _safe_log_path(request),
            response.status_code,
            duration_ms,
            request_id,
        )
        response.headers["X-Request-ID"] = request_id
        return response
