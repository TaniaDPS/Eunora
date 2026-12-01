import httpx
import pytest

from app.db.session import get_db
from app.main import app


@pytest.mark.parametrize(
    ("method", "path", "expected"),
    [
        ("get", "/api/v1/health", {200}),
        ("get", "/api/v1/ready", {200, 503}),
        ("post", "/api/v1/focus-sessions", {201, 401, 404, 409, 422}),
        ("get", "/api/v1/sessions/me", {200, 401}),
        ("post", "/api/v1/sessions/me/rotate", {200, 401}),
        ("delete", "/api/v1/sessions/me", {204, 401}),
        ("get", "/api/v1/profiles/me", {200, 401}),
        ("put", "/api/v1/profiles/me/improvement-areas", {200, 401, 422}),
        ("delete", "/api/v1/profiles/me", {200, 401}),
        ("post", "/api/v1/intentions", {201, 401, 422}),
        ("get", "/api/v1/intentions", {200, 401, 422}),
        ("get", "/api/v1/intentions/{intention_id}", {200, 401, 404, 422}),
        ("patch", "/api/v1/intentions/{intention_id}", {200, 401, 404, 422}),
        ("post", "/api/v1/focus-sessions", {201, 401, 404, 422}),
        (
            "patch",
            "/api/v1/focus-sessions/{focus_session_id}/finish",
            {200, 401, 404, 409, 422},
        ),
        ("post", "/api/v1/usage-metrics", {200, 201, 401, 403, 404, 409, 422}),
        ("get", "/api/v1/usage-metrics", {200, 401, 422}),
        ("get", "/api/v1/interventions", {200, 401, 422}),
        (
            "post",
            "/api/v1/interventions/{intervention_id}/responses",
            {200, 401, 404, 409, 422},
        ),
        (
            "get",
            "/api/v1/interventions/{intervention_id}/responses",
            {200, 401, 404, 422},
        ),
        (
            "put",
            "/api/v1/interventions/{intervention_id}/feedback",
            {200, 401, 404, 422},
        ),
        (
            "get",
            "/api/v1/profiles/me/intervention-preferences",
            {200, 401, 404},
        ),
        (
            "put",
            "/api/v1/profiles/me/intervention-preferences",
            {200, 401, 422},
        ),
        ("post", "/api/v1/privacy/consent-events", {201, 401, 409, 422}),
        ("get", "/api/v1/privacy/consent-events", {200, 401, 422}),
        ("get", "/api/v1/privacy/consents", {200, 401}),
        ("get", "/api/v1/summaries/weekly", {200, 401}),
        ("get", "/api/v1/exercises", {200, 401}),
    ],
)
def test_documented_http_statuses(method, path, expected):
    operation = app.openapi()["paths"][path][method]
    documented = {int(code) for code in operation["responses"]}

    assert expected <= documented, (
        f"{method.upper()} {path}: missing HTTP statuses {expected - documented}"
    )


def test_p06_error_response_schemas():
    schema = app.openapi()
    components = schema["components"]["schemas"]

    assert {"code", "message"} <= set(components["ErrorData"]["required"])
    assert "details" not in components["ErrorData"]["properties"]

    validation = components["ValidationErrorData"]
    assert {"code", "message", "details"} <= set(validation["required"])

    details = validation["properties"]["details"]
    assert details["items"]["$ref"] == "#/components/schemas/ValidationIssue"

    issue = components["ValidationIssue"]
    assert {"location", "message", "type"} <= set(issue["required"])


def test_p06_all_documented_errors_use_real_response_models():
    schema = app.openapi()

    for path, operations in schema["paths"].items():
        for method, operation in operations.items():
            if method not in {"get", "post", "put", "patch", "delete"}:
                continue

            for code in ("401", "403", "404", "409", "422", "429", "503"):
                response = operation["responses"].get(code)

                if response is None:
                    continue

                model = "ApiValidationErrorResponse" if code == "422" else "ApiErrorResponse"

                actual = response["content"]["application/json"]["schema"]

                assert actual == {"$ref": f"#/components/schemas/{model}"}, (
                    f"{method.upper()} {path}: incorrect schema for {code}"
                )


@pytest.mark.parametrize(
    "path",
    [
        "/api/v1/usage-metrics",
        "/api/v1/intentions",
        "/api/v1/interventions",
        "/api/v1/interventions/{intervention_id}/responses",
        "/api/v1/privacy/consent-events",
    ],
)
def test_p06_pagination_headers_are_preserved(path):
    response = app.openapi()["paths"][path]["get"]["responses"]["200"]
    headers = response["headers"]

    assert {"X-Total-Count", "X-Limit", "X-Offset"} <= set(headers)


def test_p06_metric_creation_and_replay_share_success_schema():
    responses = app.openapi()["paths"]["/api/v1/usage-metrics"]["post"]["responses"]

    created = responses["201"]["content"]["application/json"]["schema"]
    replayed = responses["200"]["content"]["application/json"]["schema"]

    assert created == replayed
    assert created == {"$ref": "#/components/schemas/UsageMetricResult"}


@pytest.mark.asyncio
async def test_p06_actual_401_matches_contract():
    transport = httpx.ASGITransport(app=app)

    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        response = await client.get("/api/v1/sessions/me")

    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"

    assert response.json() == {
        "error": {
            "code": "unauthorized",
            "message": "A valid anonymous session is required",
        }
    }


@pytest.mark.asyncio
async def test_p06_actual_422_matches_contract():
    transport = httpx.ASGITransport(app=app)

    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        response = await client.post(
            "/api/v1/sessions/anonymous",
            json={},
        )

    assert response.status_code == 422

    error = response.json()["error"]
    assert error["code"] == "validation_error"
    assert error["message"] == "The request is invalid"
    assert isinstance(error["details"], list)
    assert error["details"]

    for item in error["details"]:
        assert set(item) == {"location", "message", "type"}


@pytest.mark.asyncio
async def test_p06_actual_503_matches_contract():
    class OutdatedDatabase:
        async def scalar(self, _statement):
            return "revision_obsoleta"

    async def override_get_db():
        yield OutdatedDatabase()

    app.dependency_overrides[get_db] = override_get_db

    try:
        transport = httpx.ASGITransport(app=app)

        async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
            response = await client.get("/api/v1/ready")
    finally:
        app.dependency_overrides.pop(get_db, None)

    assert response.status_code == 503

    assert response.json() == {
        "error": {
            "code": "database_revision_mismatch",
            "message": "Database migrations are not at the required revision",
        }
    }


@pytest.mark.parametrize(
    ("method", "path"),
    [
        ("post", "/api/v1/sessions/anonymous"),
        ("post", "/api/v1/sessions/me/rotate"),
        ("post", "/api/v1/usage-metrics"),
        ("post", "/api/v1/privacy/consent-events"),
        (
            "post",
            "/api/v1/interventions/{intervention_id}/responses",
        ),
        (
            "put",
            "/api/v1/interventions/{intervention_id}/feedback",
        ),
        ("post", "/api/v1/focus-sessions"),
    ],
)
def test_rate_limited_operations_document_429(method, path):
    responses = app.openapi()["paths"][path][method]["responses"]

    assert "429" in responses
    assert "503" in responses

    throttled = responses["429"]

    assert throttled["content"]["application/json"]["schema"] == {
        "$ref": "#/components/schemas/ApiErrorResponse"
    }

    assert "Retry-After" in throttled["headers"]


@pytest.mark.parametrize(
    "model_name",
    ["AnonymousSessionCreated", "AnonymousSessionRotated"],
)
def test_p06_token_type_has_no_enum_default(model_name):
    schema = app.openapi()["components"]["schemas"][model_name]
    token_type = schema["properties"]["token_type"]

    assert "token_type" in schema["required"]
    assert token_type["const"] == "Bearer"
    assert "default" not in token_type
