"""Versioned decision evidence and its minimized acceptance predictors."""

from dataclasses import dataclass
from datetime import datetime, timedelta
from typing import Final, Literal
from uuid import UUID

from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, model_validator

from app.domain.taxonomy import ActivityCategory
from app.ml.candidate import CandidateDataError
from app.ml.dataset import FeatureValue

DATASET_VERSION: Final = "eunora-acceptance-dataset-v2"
EVIDENCE_VERSION: Final = "accumulated-rules-v1"
FEATURE_VERSION: Final = "eunora-acceptance-accumulated-features-v1"
ARTIFACT_VERSION: Final = "eunora-acceptance-rf-artifact-v2"
POPULATION: Final = "rule_eligible_accumulated_interventions_with_explicit_response"
FOCUS_RULE: Final = "rules-session-v1"
GENERAL_RULE: Final = "rules-general-v1"
CATEGORIES: Final = tuple(category.value for category in ActivityCategory)
CATEGORICAL_FEATURES: Final = ("context_type", "declared_category", "intention")
CATEGORY_FEATURES: Final = tuple(f"seconds_{category}" for category in CATEGORIES)
NUMERIC_FEATURES: Final = (
    "observed_seconds",
    "off_task_seconds",
    "horizon_seconds",
    "covered_seconds",
    "work_seconds",
    "evidence_span_seconds",
    "latest_window_age_seconds",
    "window_count",
    "category_window_count",
    "opening_count",
    "windows_with_openings_evidence",
    "previous_interventions_24h",
    *CATEGORY_FEATURES,
)
FEATURE_NAMES: Final = (*CATEGORICAL_FEATURES, *NUMERIC_FEATURES)
type Window = tuple[datetime, datetime]
type RuleRow = tuple[UUID | None, datetime, datetime, str, int, int | None, bool]


@dataclass(frozen=True, slots=True)
class RuleEvidence:
    """Inputs selected inside the rule evaluation, before the trigger is inserted."""

    context: Literal["focus_session", "general_usage_v1"]
    declared: str
    intention: Literal["focus_session", "focus_intention", "social_media", "rest"]
    floor: datetime
    end: datetime
    period_end: datetime
    threshold: int
    rows: tuple[RuleRow, ...]
    work_intervals: tuple[Window, ...] = ()
    period_start: datetime | None = None

    def snapshot(self, previous_interventions: int) -> "DecisionEvidence":
        return DecisionEvidence(
            context_type=self.context,
            declared_category=self.declared,
            intention=self.intention,
            floor=self.floor,
            end=self.end,
            period_start=self.period_start or self.floor,
            period_end=self.period_end,
            threshold_seconds=self.threshold,
            previous_interventions_24h=previous_interventions,
            windows=tuple(
                EvidenceWindow(
                    metric_id=key,
                    start=start,
                    end=end,
                    category=category,
                    observed_seconds=duration,
                    opening_count=openings,
                    contributes_to_threshold=counted,
                )
                for key, start, end, category, duration, openings, counted in self.rows
            ),
            work_intervals=tuple(
                (max(start, self.floor), min(end, self.end))
                for start, end in self.work_intervals
                if start < self.end and end > self.floor
            ),
        )


class EvidenceWindow(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, frozen=True)

    # The trigger ID is supplied by the intervention FK at extraction.
    metric_id: UUID | None
    start: AwareDatetime
    end: AwareDatetime
    category: str
    observed_seconds: int = Field(gt=0)
    opening_count: int | None = Field(ge=0)
    contributes_to_threshold: bool


class DecisionEvidence(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, frozen=True)

    context_type: Literal["focus_session", "general_usage_v1"]
    declared_category: str
    intention: Literal["focus_session", "focus_intention", "social_media", "rest"]
    floor: AwareDatetime
    end: AwareDatetime
    period_start: AwareDatetime
    period_end: AwareDatetime
    threshold_seconds: int = Field(gt=0)
    previous_interventions_24h: int = Field(ge=0)
    work_intervals: tuple[tuple[AwareDatetime, AwareDatetime], ...] = ()
    windows: tuple[EvidenceWindow, ...]

    @model_validator(mode="after")
    def validate_windows(self) -> "DecisionEvidence":
        focus = self.context_type == "focus_session"
        if (
            not self.period_start <= self.floor < self.end <= self.period_end
            or self.declared_category not in (("study", "work") if focus else ("unknown",))
            or self.intention
            not in (("focus_session", "focus_intention") if focus else ("social_media", "rest"))
            or focus != bool(self.work_intervals)
            or sum(row.metric_id is None for row in self.windows) != 1
            or sum(r.observed_seconds for r in self.windows if r.contributes_to_threshold)
            < self.threshold_seconds
        ):
            raise ValueError("Invalid accumulated decision evidence.")
        previous_end = self.floor
        for start, end in self.work_intervals:
            if not previous_end <= start < end <= self.end:
                raise ValueError("Invalid accumulated work intervals.")
            previous_end = end
        ids = [row.metric_id for row in self.windows]
        keys = {(row.start, row.end, row.category) for row in self.windows}
        if len(set(ids)) != len(ids) or len(keys) != len(ids):
            raise ValueError("Duplicate accumulated evidence.")
        by_window: dict[Window, int] = {}
        for row in self.windows:
            window = row.start, row.end
            if (
                not self.floor <= row.start < row.end <= self.end
                or row.category not in CATEGORIES
                or (row.metric_id is None and not row.contributes_to_threshold)
                or (not focus and not row.contributes_to_threshold)
                or (
                    focus
                    and not any(
                        start <= row.start < row.end <= end for start, end in self.work_intervals
                    )
                )
            ):
                raise ValueError("Invalid accumulated evidence window.")
            by_window[window] = by_window.get(window, 0) + row.observed_seconds
        previous_end = self.floor
        for (start, end), seconds in sorted(by_window.items()):
            if start < previous_end or seconds > (end - start).total_seconds():
                raise ValueError("Invalid accumulated window budget.")
            previous_end = end
        return self

    def predictors(self) -> dict[str, FeatureValue]:
        distinct = {(row.start, row.end) for row in self.windows}
        start = min(row.start for row in self.windows)
        end = max(row.end for row in self.windows)
        categories = dict.fromkeys(CATEGORIES, 0)
        for row in self.windows:
            categories[row.category] += row.observed_seconds
        return {
            "context_type": self.context_type,
            "declared_category": self.declared_category,
            "intention": self.intention,
            "observed_seconds": sum(categories.values()),
            "off_task_seconds": sum(
                row.observed_seconds for row in self.windows if row.contributes_to_threshold
            )
            if self.context_type == "focus_session"
            else 0,
            "horizon_seconds": (self.end - self.floor).total_seconds(),
            "covered_seconds": sum(
                (end - start for start, end in distinct), timedelta()
            ).total_seconds(),
            "work_seconds": sum(
                (end - start for start, end in self.work_intervals), timedelta()
            ).total_seconds(),
            "evidence_span_seconds": (end - start).total_seconds(),
            "latest_window_age_seconds": (self.end - end).total_seconds(),
            "window_count": len(distinct),
            "category_window_count": len(self.windows),
            "opening_count": sum(row.opening_count or 0 for row in self.windows),
            "windows_with_openings_evidence": sum(
                row.opening_count is not None for row in self.windows
            ),
            "previous_interventions_24h": self.previous_interventions_24h,
            **{f"seconds_{category}": seconds for category, seconds in categories.items()},
        }


def feature_values(features: dict[str, FeatureValue]) -> tuple[FeatureValue, ...]:
    """Validate the same ordered inputs at the offline and runtime boundaries."""
    if set(features) != set(FEATURE_NAMES):
        raise CandidateDataError("Incompatible accumulated predictors.")
    context, declared, intention = (features[key] for key in CATEGORICAL_FEATURES)
    focus = context == "focus_session"
    if (
        context not in ("focus_session", "general_usage_v1")
        or declared not in (("study", "work") if focus else ("unknown",))
        or intention
        not in (("focus_session", "focus_intention") if focus else ("social_media", "rest"))
    ):
        raise CandidateDataError("Invalid accumulated predictor context.")
    numbers: dict[str, float] = {}
    durations = {
        "horizon_seconds",
        "covered_seconds",
        "work_seconds",
        "evidence_span_seconds",
        "latest_window_age_seconds",
    }
    for key in NUMERIC_FEATURES:
        value = features[key]
        if isinstance(value, str) or type(value) not in (int, float) or not 0 <= value <= 10**12:
            raise CandidateDataError("Invalid accumulated predictor value.")
        if key not in durations and type(value) is not int:
            raise CandidateDataError("Invalid accumulated predictor count.")
        numbers[key] = value
    observed = numbers["observed_seconds"]
    covered = numbers["covered_seconds"]
    work = numbers["work_seconds"]
    if (
        not 0 < observed <= covered <= numbers["horizon_seconds"]
        or not covered <= numbers["evidence_span_seconds"] <= numbers["horizon_seconds"]
        or numbers["latest_window_age_seconds"] + numbers["evidence_span_seconds"]
        > numbers["horizon_seconds"] + 1e-6
        or sum(numbers[key] for key in CATEGORY_FEATURES) != observed
        or not 1 <= numbers["window_count"] <= numbers["category_window_count"]
        or numbers["windows_with_openings_evidence"] > numbers["category_window_count"]
        or (numbers["windows_with_openings_evidence"] == 0 and numbers["opening_count"] != 0)
        or (focus and not 0 < numbers["off_task_seconds"] <= observed)
        or (focus and not covered <= work <= numbers["horizon_seconds"])
        or (not focus and (work or numbers["off_task_seconds"]))
    ):
        raise CandidateDataError("Inconsistent accumulated predictors.")
    return tuple(features[name] for name in FEATURE_NAMES)
