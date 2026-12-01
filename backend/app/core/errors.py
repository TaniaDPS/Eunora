import logging
from typing import Any, cast

from fastapi import Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

logger = logging.getLogger(__name__)


class AppError(Exception):
    def __init__(
        self, status_code: int, code: str, message: str, headers: dict[str, str] | None = None
    ) -> None:
        self.status_code = status_code
        self.code = code
        self.message = message
        self.headers = headers
        super().__init__(message)


class NotFoundError(AppError):
    def __init__(self, resource: str) -> None:
        super().__init__(404, "not_found", f"{resource} was not found")


class ConflictError(AppError):
    def __init__(self, message: str) -> None:
        super().__init__(409, "conflict", message)


class AuthenticationError(AppError):
    def __init__(self) -> None:
        super().__init__(
            401,
            "unauthorized",
            "A valid anonymous session is required",
            headers={"WWW-Authenticate": "Bearer"},
        )


def error_body(code: str, message: str, details: Any | None = None) -> dict[str, Any]:
    body: dict[str, Any] = {"error": {"code": code, "message": message}}
    if details is not None:
        body["error"]["details"] = details
    return body


async def app_error_handler(_: Request, exc: Exception) -> JSONResponse:
    app_error = cast(AppError, exc)
    return JSONResponse(
        status_code=app_error.status_code,
        content=error_body(app_error.code, app_error.message),
        headers=app_error.headers,
    )


async def validation_error_handler(_: Request, exc: Exception) -> JSONResponse:
    validation_error = cast(RequestValidationError, exc)
    details = [
        {"location": list(item["loc"]), "message": item["msg"], "type": item["type"]}
        for item in validation_error.errors()
    ]
    return JSONResponse(
        status_code=422,
        content=error_body("validation_error", "The request is invalid", details),
    )


async def integrity_error_handler(_: Request, __: Exception) -> JSONResponse:
    return JSONResponse(
        status_code=409,
        content=error_body("conflict", "The operation conflicts with existing data"),
    )


async def http_exception_handler(_: Request, exc: Exception) -> JSONResponse:
    http_error = cast(StarletteHTTPException, exc)

    if http_error.status_code == 404:
        return JSONResponse(
            status_code=404,
            content=error_body(
                "route_not_found",
                "The request route was not found",
            ),
            headers=http_error.headers,
        )

    if http_error.status_code == 405:
        return JSONResponse(
            status_code=405,
            content=error_body(
                "method_not_allowed",
                "The HTTP method is not allowed for this route",
            ),
            headers=http_error.headers,
        )

    return JSONResponse(
        status_code=http_error.status_code,
        content=error_body(
            "http_error",
            "The HTTP request could not be completed",
        ),
        headers=http_error.headers,
    )


async def unhandled_exception_handler(request: Request, exc: Exception) -> JSONResponse:
    request_id = getattr(request.state, "request_id", "unknown")

    logger.error(
        "Unhandled application error request_id=%s",
        request_id,
        exc_info=(type(exc), exc, exc.__traceback__),
    )

    return JSONResponse(
        status_code=500,
        content=error_body(
            "internal_server_error",
            "An unexpected internal error occurred",
        ),
        headers={"X-Request-ID": request_id},
    )
