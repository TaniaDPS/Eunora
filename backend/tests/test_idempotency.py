from datetime import UTC, datetime, timedelta
from uuid import uuid4

from app.schemas.mvp import UsageMetricCreate
from app.services.metrics import metric_payload_fingerprint


def payload(observed_seconds: int = 300) -> UsageMetricCreate:
    now = datetime.now(UTC)
    return UsageMetricCreate(
        client_metric_id=uuid4(),
        observed_category="social",
        category_taxonomy_version="categories-provisional-v1",
        window_start=now - timedelta(minutes=10),
        window_end=now,
        observed_duration_seconds=observed_seconds,
        opening_count=3,
    )


def test_fingerprint_is_stable_across_client_id_retries() -> None:
    first = payload()
    retry = first.model_copy(update={"client_metric_id": uuid4()})

    assert metric_payload_fingerprint(first) == metric_payload_fingerprint(retry)


def test_fingerprint_changes_when_metric_content_changes() -> None:
    original = payload()
    changed = original.model_copy(update={"observed_duration_seconds": 200})

    assert metric_payload_fingerprint(original) != metric_payload_fingerprint(changed)
