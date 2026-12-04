from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.core.errors import AppError
from app.domain.enums import ConsentType
from app.main import app
from app.schemas.wellbeing import WellbeingCheckInCreate
from app.services.consents import current_notice_version
from app.services.wellbeing import history_statement


@pytest.mark.parametrize(
    "change",
    [
        {"mood": True},
        {"mood": 0},
        {"mood": 6},
        {"mood": "3"},
        {"mood": 3.0},
        {"energy": False},
        {"energy": 0},
        {"energy": 6},
        {"energy": None},
        {"note": "private"},
        {"text": "private"},
        {"profile_id": str(uuid4())},
        {"time_zone": "local"},
        {"time_zone": "../UTC"},
        {"recorded_at": "2026-11-10T12:00:00"},
    ],
)
def test_rejects_coercions_text_unknown_zones_and_naive_instants(change):
    with pytest.raises(ValidationError):
        WellbeingCheckInCreate.model_validate(
            {
                "recorded_at": datetime.now(UTC),
                "time_zone": "America/Santiago",
                "consent_event_at": datetime.now(UTC),
                "consent_notice_version": "wellbeing-v2",
                "mood": 3,
                "energy": 4,
                **change,
            }
        )


def test_independent_purpose_and_authenticated_numeric_contract():
    assert current_notice_version(ConsentType.WELLBEING_HISTORY) == "wellbeing-v2"
    schema = app.openapi()
    assert set(schema["components"]["schemas"]["WellbeingCheckInCreate"]["properties"]) == {
        "recorded_at",
        "time_zone",
        "mood",
        "energy",
        "consent_event_at",
        "consent_notice_version",
    }
    for path, operations in schema["paths"].items():
        if "/wellbeing-check-ins" in path:
            for operation in operations.values():
                assert operation["security"] == [{"HTTPBearer": []}]


@pytest.mark.parametrize("days", [0, -1, 91])
def test_rejects_invalid_or_unbounded_range(days):
    now = datetime.now(UTC)
    with pytest.raises(AppError) as error:
        history_statement(uuid4(), now, now + timedelta(days=days))
    assert error.value.status_code == 422
