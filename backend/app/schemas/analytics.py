from datetime import date, datetime
from typing import Literal

from pydantic import Field

from app.schemas.mvp import ApiSchema


class AnalyticsBucket(ApiSchema):
    start: datetime
    end: datetime
    label: str
    usage_seconds: int | None = None
    usage_by_category: dict[str, int] = Field(default_factory=dict)
    usage_windows: int = 0
    usage_excluded_windows: int = 0
    usage_boundary_windows: int = 0
    usage_partial_windows: int = 0
    usage_coverage_seconds: int = 0
    usage_complete_coverage_seconds: int = 0
    focus_effective_seconds: int | None = None
    focus_unknown_sessions: int = 0
    focus_completed: int = 0
    pauses_completed: int = 0
    pauses_abandoned: int = 0
    pause_effective_seconds: int | None = None
    pause_boundary_executions: int = 0
    pause_unknown_executions: int = 0
    interventions_generated: int = 0
    intervention_responses: dict[str, int] = Field(default_factory=dict)
    interventions_requested: int = 0
    requested_intervention_responses: dict[str, int] = Field(default_factory=dict)
    habits_completed: int | None = None
    goals_completed_events: int = 0
    goals_reopened_events: int = 0
    tasks_completed_events: int = 0
    tasks_reopened_events: int = 0


class AnalyticsReport(ApiSchema):
    schema_version: Literal["analytics-v1"] = "analytics-v1"
    start_date: date
    end_date: date
    time_zone: str
    generated_at: datetime
    period: AnalyticsBucket
    comparison: AnalyticsBucket
    comparison_kind: Literal["preceding_equal_elapsed_time"] = "preceding_equal_elapsed_time"
    usage_change_percent: float | None = None
    focus_change_percent: float | None = None
    daily: list[AnalyticsBucket]
    hourly: list[AnalyticsBucket]
    goals_completed_current: int
    goals_completed_in_period_current: int
    goals_current: int
    profile_created_at: datetime
    days_since_profile_creation: int
    progress_history_kind: Literal["recorded_transitions_only"] = "recorded_transitions_only"
    habit_date_kind: Literal["recorded_habit_calendar_date"] = "recorded_habit_calendar_date"
