from typing import Any

from app.schemas.errors import ApiErrorResponse, ApiValidationErrorResponse

DESCRIPTIONS = {
    401: "Anonymous session required",
    403: "Required consent or permission missing",
    404: "Resource not found",
    409: "Conflict with current resource state",
    413: "Complete export exceeds the supported snapshot size",
    422: "Request validation error",
    429: "Rate limit exceeded",
    503: "Database not ready",
}


def error_responses(*codes: int) -> dict[int | str, dict[str, Any]]:
    responses: dict[int | str, dict[str, Any]] = {
        code: {
            "model": (ApiValidationErrorResponse if code == 422 else ApiErrorResponse),
            "description": DESCRIPTIONS[code],
        }
        for code in codes
    }

    if 429 in responses:
        responses[429]["headers"] = {
            "Retry-After": {
                "description": "Seconds until the current rate-limit window expires",
                "schema": {"type": "integer", "minimum": 1},
            }
        }

    return responses
