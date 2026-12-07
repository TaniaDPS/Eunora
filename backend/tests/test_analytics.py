from datetime import UTC, date, datetime, timedelta
from uuid import uuid4
from zoneinfo import ZoneInfo

import pytest

from app.models import AnonymousProfile, FocusSession, UsageMetric
from app.models.exercise_executions import ExerciseExecution
from app.services.analytics import Sources, bucket, render, union_seconds, usage_windows


def empty():
    return Sources([], [], [], [], [], [], [], [], [], set())


def metric(start, end, seconds, category="social", coverage=True):
    return UsageMetric(
        window_start=start,
        window_end=end,
        observed_duration_seconds=seconds,
        observed_category=category,
        coverage_complete=coverage,
    )


def test_usage_deduplicates_equal_windows_without_discarding_distinct_categories():
    start = datetime(2026, 11, 1, tzinfo=UTC)
    end = start + timedelta(hours=1)
    data = empty()
    data.usage = usage_windows(
        [metric(start, end, 600), metric(start, end, 600), metric(start, end, 300, "study")]
    )
    result = bucket(data, start, end, "day")
    assert result.usage_seconds == 900
    assert result.usage_windows == 1
    assert result.usage_by_category == {"social": 600, "study": 300}
    assert result.usage_complete_coverage_seconds == 3600


@pytest.mark.parametrize("conflicting", [False, True])
def test_ambiguous_overlaps_and_conflicting_duplicates_are_excluded(conflicting):
    start = datetime(2026, 11, 1, tzinfo=UTC)
    a = metric(start, start + timedelta(hours=1), 600)
    b = metric(
        start if conflicting else start + timedelta(minutes=30),
        start + timedelta(hours=1 if conflicting else 2),
        700,
    )
    data = empty()
    data.usage = usage_windows([a, b])
    result = bucket(data, start, start + timedelta(hours=3), "period")
    assert result.usage_seconds is None
    assert result.usage_excluded_windows == (1 if conflicting else 2)
    assert result.usage_coverage_seconds == 0


def test_boundary_window_is_not_assigned_wholly_to_either_day_or_hour():
    start = datetime(2026, 11, 1, tzinfo=UTC)
    midnight = start + timedelta(days=1)
    data = empty()
    data.usage = usage_windows(
        [metric(midnight - timedelta(minutes=10), midnight + timedelta(minutes=10), 900)]
    )
    assert bucket(data, start, midnight + timedelta(days=1), "period").usage_seconds == 900
    for a, b in [(start, midnight), (midnight, midnight + timedelta(days=1))]:
        result = bucket(data, a, b, "day")
        assert result.usage_seconds is None
        assert result.usage_boundary_windows == 1
    assert bucket(data, midnight - timedelta(hours=1), midnight, "hour").usage_seconds is None


@pytest.mark.parametrize("coverage", [False, None])
def test_partial_capture_is_observed_data_without_claiming_complete_coverage(coverage):
    start = datetime(2026, 11, 1, tzinfo=UTC)
    data = empty()
    data.usage = usage_windows([metric(start, start + timedelta(hours=1), 120, coverage=coverage)])
    result = bucket(data, start, start + timedelta(days=1), "day")
    assert result.usage_seconds == 120
    assert result.usage_partial_windows == 1
    assert result.usage_complete_coverage_seconds == 0


def test_missing_capture_and_observed_zero_are_distinct():
    start = datetime(2026, 11, 1, tzinfo=UTC)
    end = start + timedelta(hours=1)
    data = empty()
    assert bucket(data, start, end, "hour").usage_seconds is None
    data.usage = usage_windows([metric(start, end, 0, "unknown")])
    result = bucket(data, start, end, "hour")
    assert result.usage_seconds == 0
    assert result.usage_by_category == {"unknown": 0}


def test_focus_union_clips_midnight_and_never_double_counts_intervals():
    start = datetime(2026, 11, 1, tzinfo=UTC)
    midnight = start + timedelta(days=1)
    interval = (midnight - timedelta(minutes=10), midnight + timedelta(minutes=10))
    assert union_seconds([interval, interval], start, midnight) == 600
    assert union_seconds([interval], midnight, midnight + timedelta(days=1)) == 600
    data = empty()
    focus = FocusSession(
        id=uuid4(), started_at=interval[0], ended_at=interval[1], timing_version=None
    )
    data.focuses = [focus]
    result = bucket(data, start, midnight, "day")
    assert result.focus_effective_seconds is None
    assert result.focus_unknown_sessions == 1


def test_abandoned_pause_without_clock_keeps_unknown_duration():
    start = datetime(2026, 11, 1, tzinfo=UTC)
    data = empty()
    data.pauses = [
        ExerciseExecution(
            status="abandoned",
            started_at=start,
            ended_at=start + timedelta(seconds=60),
            effective_seconds=None,
        )
    ]
    result = bucket(data, start, start + timedelta(days=1), "day")
    assert result.pauses_abandoned == 1
    assert result.pauses_completed == 0
    assert result.pause_unknown_executions == 1
    assert result.pause_effective_seconds is None


@pytest.mark.parametrize(
    "selected,expected_hours", [(date(2026, 3, 8), 23), (date(2026, 11, 1), 25)]
)
def test_local_calendar_hours_preserve_dst_days(selected, expected_hours):
    zone = ZoneInfo("America/New_York")
    profile = AnonymousProfile(created_at=datetime(2026, 1, 1, tzinfo=UTC))
    now = datetime.combine(selected + timedelta(days=1), datetime.min.time(), zone).astimezone(UTC)
    result = render(empty(), profile, selected, selected, zone, now)
    assert len(result.hourly) == expected_hours
    assert (result.period.end - result.period.start).total_seconds() == expected_hours * 3600
    assert len({h.label for h in result.hourly}) == expected_hours
    assert (
        result.comparison.end - result.comparison.start == result.period.end - result.period.start
    )


def test_usage_comparison_requires_complete_comparable_coverage():
    start = datetime(2026, 11, 1, tzinfo=UTC)
    end = start + timedelta(days=1)
    profile = AnonymousProfile(created_at=start - timedelta(days=10))
    data = empty()
    data.usage = usage_windows(
        [metric(start, end, 120), metric(start - timedelta(days=1), start, 60)]
    )
    result = render(data, profile, start.date(), start.date(), ZoneInfo("UTC"), end)
    assert result.usage_change_percent == 100
    data.usage[0].complete = False
    assert (
        render(data, profile, start.date(), start.date(), ZoneInfo("UTC"), end).usage_change_percent
        is None
    )


def test_ana02_controlled_usage_categories_and_replay():
    """Three synthetic category aggregates, no physical Android data."""
    start = datetime(2026, 12, 6, 15, tzinfo=UTC)
    end = start + timedelta(minutes=5)
    data = empty()
    social = metric(start, end, 120, "social")
    data.usage = usage_windows(
        [social, metric(start, end, 60, "video"), metric(start, end, 90, "study"), social]
    )
    result = bucket(data, start, end, "controlled")
    assert result.usage_seconds == 270
    assert result.usage_by_category == {"social": 120, "video": 60, "study": 90}
    assert result.usage_windows == 1
    assert bucket(data, end, end + timedelta(minutes=5), "empty").usage_seconds is None
