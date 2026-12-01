from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.core.security import generate_session_token, hash_session_token
from app.schemas.mvp import (
    ConsentEventCreate,
    FocusSessionCreate,
    IntentionCreate,
    UsageMetricCreate,
)


def valid_metric() -> dict[str, object]:
    now = datetime.now(UTC)
    return {
        "client_metric_id": str(uuid4()),
        "observed_category": "social",
        "category_taxonomy_version": "categories-provisional-v1",
        "window_start": (now - timedelta(minutes=10)).isoformat(),
        "window_end": now.isoformat(),
        "observed_duration_seconds": 300,
        "opening_count": 3,
    }


def test_session_token_is_hashed_before_persistence() -> None:
    token = generate_session_token()
    token_hash = hash_session_token(token)

    assert token.startswith("bd_")
    assert len(token_hash) == 64
    assert token != token_hash
    assert token not in token_hash


def test_intention_contract_rejects_free_text_title() -> None:
    now = datetime.now(UTC)
    with pytest.raises(ValidationError):
        IntentionCreate.model_validate(
            {
                "title": "Personal medical appointment",
                "category": "other",
                "category_taxonomy_version": "categories-provisional-v1",
                "starts_at": now.isoformat(),
            }
        )


def test_focus_contract_rejects_free_text_activity() -> None:
    with pytest.raises(ValidationError):
        FocusSessionCreate.model_validate(
            {
                "activity": "Private client project",
                "category": "work",
                "category_taxonomy_version": "categories-provisional-v1",
                "planned_duration_seconds": 600,
            }
        )


@pytest.mark.parametrize(
    "field,value",
    [
        ("package_name", "com.example.private"),
        ("detailed_events", [{"opened_at": "2026-08-29T10:01:00Z"}]),
        ("notification_content", "private message"),
        ("title", "free text"),
        ("activity", "free text"),
        ("android_id", "device-identifier"),
    ],
)
def test_usage_contract_rejects_unapproved_fields(field: str, value: object) -> None:
    payload = valid_metric()
    payload[field] = value

    with pytest.raises(ValidationError):
        UsageMetricCreate.model_validate(payload)


def test_metric_window_too_far_in_future_is_rejected() -> None:
    payload = valid_metric()
    future = datetime.now(UTC) + timedelta(hours=2)
    payload["window_start"] = (future - timedelta(minutes=10)).isoformat()
    payload["window_end"] = future.isoformat()

    with pytest.raises(ValidationError, match="too far in the future"):
        UsageMetricCreate.model_validate(payload)


def test_metric_window_longer_than_24_hours_is_rejected() -> None:
    payload = valid_metric()
    now = datetime.now(UTC)
    payload["window_start"] = (now - timedelta(hours=25)).isoformat()
    payload["window_end"] = now.isoformat()

    with pytest.raises(ValidationError, match="cannot exceed 24 hours"):
        UsageMetricCreate.model_validate(payload)


def test_consent_type_is_controlled() -> None:
    with pytest.raises(ValidationError):
        ConsentEventCreate.model_validate(
            {
                "consent_type": "arbitrary-purpose",
                "action": "granted",
                "notice_version": "v1",
            }
        )


def test_privacy_notice_cannot_be_used_as_processing_consent() -> None:
    with pytest.raises(ValidationError, match="only supports acknowledged"):
        ConsentEventCreate.model_validate(
            {
                "consent_type": "privacy_notice",
                "action": "granted",
                "notice_version": "v1",
            }
        )
