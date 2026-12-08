from datetime import date
from typing import Literal, TypedDict

type ContentCategory = Literal["wellbeing", "study", "personal", "work", "other"]
type TimeframeMode = Literal["thisWeek", "thisMonth", "date", "noDate", "continuous"]


class TimeframeValue(TypedDict):
    mode: TimeframeMode
    date: date | None


# Persisted bits. Titles retain the BE-5 contract and cannot be cleared.
CLEARED_CONTENT_BITS = {
    "category": 1,
    "timeframe": 2,
    "goal_id": 4,
    "estimated_duration_minutes": 8,
}


def cleared_content_fields(mask: int | None) -> list[str]:
    return [name for name, bit in CLEARED_CONTENT_BITS.items() if (mask or 0) & bit]
