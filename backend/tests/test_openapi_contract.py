import pytest

from app.main import app
from app.schemas.mvp import IntentionUpdate


def _contains_null_type(schema: object) -> bool:
    if isinstance(schema, dict):
        field_type = schema.get("type")
        if field_type == "null" or (isinstance(field_type, list) and "null" in field_type):
            return True
        return any(_contains_null_type(value) for value in schema.values())
    if isinstance(schema, list):
        return any(_contains_null_type(value) for value in schema)
    return False


def test_critical_openapi_contract_is_minimized_and_secured() -> None:
    schema = app.openapi()
    components = schema["components"]["schemas"]
    intention_properties = components["IntentionCreate"]["properties"]
    focus_properties = components["FocusSessionCreate"]["properties"]
    metric_properties = components["UsageMetricCreate"]["properties"]

    assert "title" not in intention_properties
    assert "activity" not in focus_properties
    assert "client_metric_id" in metric_properties
    assert "observed_category" in metric_properties
    assert "expected_duration_seconds" not in metric_properties
    assert schema["paths"]["/api/v1/usage-metrics"]["post"]["security"]
    assert schema["paths"]["/api/v1/profiles/me"]["delete"]["security"]


def test_intention_patch_contract_is_partial_public_and_secured() -> None:
    schema = app.openapi()
    patch = schema["paths"]["/api/v1/intentions/{intention_id}"]["patch"]
    update = schema["components"]["schemas"]["IntentionUpdate"]

    assert patch["security"] == [{"HTTPBearer": []}]
    assert patch["requestBody"]["content"]["application/json"]["schema"] == {
        "$ref": "#/components/schemas/IntentionUpdate"
    }
    assert patch["responses"]["200"]["content"]["application/json"]["schema"] == {
        "$ref": "#/components/schemas/IntentionRead"
    }
    assert update.get("required", []) == []
    assert update["additionalProperties"] is False
    assert set(update["properties"]) == {
        "category",
        "category_taxonomy_version",
        "starts_at",
        "ends_at",
        "status",
    }


@pytest.mark.parametrize("field", ["category", "category_taxonomy_version", "starts_at", "status"])
def test_intention_update_openapi_does_not_advertise_rejected_nulls(field: str) -> None:
    update = app.openapi()["components"]["schemas"]["IntentionUpdate"]

    assert not _contains_null_type(update["properties"][field])
    assert field not in update.get("required", [])


def test_intention_update_openapi_allows_null_only_for_end() -> None:
    update = app.openapi()["components"]["schemas"]["IntentionUpdate"]

    assert _contains_null_type(update["properties"]["ends_at"])
    assert update.get("required", []) == []
    omitted = IntentionUpdate.model_validate({})
    assert omitted.model_fields_set == set()
    assert omitted.model_dump(exclude_unset=True) == {}


def test_consent_state_openapi_preserves_fields_and_adds_version_status() -> None:
    schema = app.openapi()
    state = schema["components"]["schemas"]["ConsentStateRead"]
    properties = state["properties"]

    assert set(properties) == {
        "consent_type",
        "is_active",
        "last_action",
        "notice_version",
        "occurred_at",
        "required_notice_version",
        "is_current",
    }
    assert properties["required_notice_version"]["type"] == "string"
    assert properties["is_current"]["type"] == "boolean"
    assert {"required_notice_version", "is_current"} <= set(state["required"])
    assert _contains_null_type(properties["notice_version"])
    endpoint = schema["paths"]["/api/v1/privacy/consents"]["get"]
    assert endpoint["security"] == [{"HTTPBearer": []}]
    assert endpoint["responses"]["200"]["content"]["application/json"]["schema"] == {
        "items": {"$ref": "#/components/schemas/ConsentStateRead"},
        "type": "array",
        "title": "Response Get Consent States Api V1 Privacy Consents Get",
    }


def test_intervention_response_requires_uuid_client_response_id() -> None:
    schema = app.openapi()
    intervention_response = schema["components"]["schemas"]["InterventionResponse"]
    properties = intervention_response["properties"]

    assert "client_response_id" in properties
    assert "client_response_id" in intervention_response["required"]
    assert properties["client_response_id"]["type"] == "string"
    assert properties["client_response_id"]["format"] == "uuid"
