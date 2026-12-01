from datetime import UTC, datetime, timedelta

MAX_INTENTION_DURATION_SECONDS = 86_400


def validate_intention_window(
    starts_at: datetime,
    ends_at: datetime | None,
) -> None:
    if ends_at is None:
        return

    # Los timestamps sin zona recuperados de SQLite se interpretan como UTC.
    if starts_at.tzinfo is None:
        starts_at = starts_at.replace(tzinfo=UTC)

    if ends_at.tzinfo is None:
        ends_at = ends_at.replace(tzinfo=UTC)

    duration = ends_at - starts_at

    if duration <= timedelta(0):
        raise ValueError("ends_at must be later than starts_at")

    if duration > timedelta(seconds=MAX_INTENTION_DURATION_SECONDS):
        raise ValueError("intention duration cannot exceed 86400 seconds")
