from datetime import UTC, datetime, time
from typing import Literal, Self
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import (
    AwareDatetime,
    BaseModel,
    ConfigDict,
    Field,
    field_validator,
    model_validator,
)
from pydantic.json_schema import SkipJsonSchema

from app.core.config import settings
from app.domain.enums import (
    ConsentAction,
    ConsentType,
    DetectionContextType,
    FeedbackRating,
    FocusOutcome,
    GuidingIntentionArea,
    GuidingStatementKind,
    ImprovementArea,
    IntentionStatus,
    InterventionStatus,
    SuggestionFrequency,
)
from app.domain.intention_limits import validate_intention_window
from app.domain.intervention_frequency import (
    DEFAULT_INTERVENTION_LIMIT,
    effective_intervention_limit,
)
from app.domain.requested_interventions import (
    MANUAL_PREFIX,
    MANUAL_STRATEGY,
    PRESET_MESSAGES,
    recommended_exercise,
)
from app.domain.taxonomy import ActivityCategory, CategoryTaxonomyVersion


class ApiSchema(BaseModel):
    model_config = ConfigDict(extra="forbid", from_attributes=True)


class AnonymousSessionCreate(ApiSchema):
    privacy_notice_acknowledged: Literal[True]
    privacy_notice_version: str = Field(min_length=1, max_length=30)
    client_session_token: str

    @field_validator("client_session_token")
    @classmethod
    def validate_client_token(cls, value: str) -> str:
        from app.core.security import validate_session_token

        return validate_session_token(value)


class AnonymousSessionCreated(ApiSchema):
    profile_id: UUID
    session_token: str
    token_type: Literal["Bearer"]
    created_at: datetime
    recovery_limitation: str


class ProfileRead(ApiSchema):
    id: UUID
    display_name: str | None = None
    improvement_areas: list[ImprovementArea]
    created_at: datetime


class DisplayNameUpdate(ApiSchema):
    display_name: str = Field(min_length=1, max_length=40)

    @field_validator("display_name", mode="before")
    @classmethod
    def normalize_name(cls, value: object) -> object:
        return " ".join(value.split()) if isinstance(value, str) else value


class ImprovementAreasUpdate(ApiSchema):
    improvement_areas: list[ImprovementArea] = Field(min_length=1, max_length=6)

    @model_validator(mode="after")
    def areas_must_be_unique(self) -> "ImprovementAreasUpdate":
        if len(self.improvement_areas) != len(set(self.improvement_areas)):
            raise ValueError("improvement_areas must not contain duplicates")
        return self


class GuidingIntentionCreate(ApiSchema):
    client_guiding_intention_id: UUID
    area: GuidingIntentionArea
    statement_kind: GuidingStatementKind
    statement_key: str | None = Field(
        default=None,
        min_length=1,
        max_length=64,
        pattern=r"^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$",
    )
    suggestion_frequency: SuggestionFrequency

    @model_validator(mode="after")
    def statement_matches_kind(self) -> Self:
        if self.statement_kind == GuidingStatementKind.PRESET and self.statement_key is None:
            raise ValueError("preset requires statement_key")
        if (
            self.statement_kind == GuidingStatementKind.CUSTOM_LOCAL
            and self.statement_key is not None
        ):
            raise ValueError("custom_local must not include statement_key")
        return self


class GuidingIntentionRead(ApiSchema):
    id: UUID
    client_guiding_intention_id: UUID
    area: GuidingIntentionArea
    statement_kind: GuidingStatementKind
    statement_key: str | None
    suggestion_frequency: SuggestionFrequency
    started_at: datetime
    ended_at: datetime | None
    created_at: datetime
    updated_at: datetime


class IntentionCreate(ApiSchema):
    category: ActivityCategory
    category_taxonomy_version: CategoryTaxonomyVersion
    starts_at: AwareDatetime
    ends_at: AwareDatetime | None = None

    @model_validator(mode="after")
    def end_must_follow_start(self) -> "IntentionCreate":
        validate_intention_window(self.starts_at, self.ends_at)
        return self


class IntentionUpdate(ApiSchema):
    category: ActivityCategory | SkipJsonSchema[None] = None
    category_taxonomy_version: CategoryTaxonomyVersion | SkipJsonSchema[None] = None
    starts_at: AwareDatetime | SkipJsonSchema[None] = None
    ends_at: AwareDatetime | None = None
    status: IntentionStatus | SkipJsonSchema[None] = None

    @model_validator(mode="after")
    def category_and_version_change_together(self) -> Self:
        for field in self.model_fields_set - {"ends_at"}:
            if getattr(self, field) is None:
                raise ValueError(f"{field} must not be null")

        if ("category" in self.model_fields_set) != (
            "category_taxonomy_version" in self.model_fields_set
        ):
            raise ValueError("category and category_taxonomy_version must be updated together")

        if self.starts_at is not None and self.ends_at is not None:
            validate_intention_window(self.starts_at, self.ends_at)

        return self


class IntentionRead(ApiSchema):
    id: UUID
    category: ActivityCategory
    category_taxonomy_version: CategoryTaxonomyVersion
    starts_at: datetime
    ends_at: datetime | None
    status: IntentionStatus
    created_at: datetime
    updated_at: datetime


class FocusSessionCreate(ApiSchema):
    client_focus_id: UUID
    intention_id: UUID | None = None
    category: ActivityCategory
    category_taxonomy_version: CategoryTaxonomyVersion
    planned_duration_seconds: int = Field(ge=60, le=86_400)
    goal_task_id: UUID | None = None
    agenda_item_id: UUID | None = None

    @model_validator(mode="after")
    def single_source(self) -> Self:
        if self.goal_task_id is not None and self.agenda_item_id is not None:
            raise ValueError("provide at most one task or agenda source")
        return self


class FocusSessionFinish(ApiSchema):
    outcome: Literal[FocusOutcome.COMPLETED, FocusOutcome.ABANDONED]
    client_finish_id: UUID | None = None
    ended_at: AwareDatetime | None = None

    @model_validator(mode="after")
    def client_time_requires_replay_key(self) -> Self:
        if self.ended_at is not None and self.client_finish_id is None:
            raise ValueError("ended_at requires client_finish_id")
        return self


class FocusSessionRead(ApiSchema):
    id: UUID
    client_focus_id: UUID
    intention_id: UUID | None
    category: ActivityCategory
    category_taxonomy_version: CategoryTaxonomyVersion
    planned_duration_seconds: int
    started_at: datetime
    ended_at: datetime | None
    outcome: FocusOutcome
    goal_task_id: UUID | None = None
    agenda_item_id: UUID | None = None
    timing_version: Literal["focus-v1", "legacy-partial"] | None = None
    phase: Literal["work", "paused_work", "rest", "paused_rest", "ended"] | None = None
    effective_duration_seconds: int | None = None


class FocusEventCreate(ApiSchema):
    client_event_id: UUID
    action: Literal["pause", "resume", "start_rest", "end_rest"]
    occurred_at: AwareDatetime | None = None


class FocusEventRead(ApiSchema):
    id: UUID
    client_event_id: UUID
    sequence: int
    action: Literal["start", "pause", "resume", "start_rest", "end_rest", "completed", "abandoned"]
    phase_after: Literal["work", "paused_work", "rest", "paused_rest", "ended"]
    occurred_at: datetime
    received_at: datetime


class UsageMetricCreate(ApiSchema):
    client_metric_id: UUID
    capture_context: Literal["general_usage_v1", "focus_work_v1", "unknown_v1"] | None = Field(
        default=None,
        description=(
            "Opt-in capture contract: explicit everyday usage, a focus-v1 work block, or "
            "unknown context. Omission preserves historical context and consent semantics. "
            "Versioned captures require consent throughout capture and reception. "
            "General/unknown captures additionally require expanded notice authorization "
            "and server enablement, which is off by default."
        ),
    )
    intention_id: UUID | None = None
    focus_session_id: UUID | None = None
    observed_category: ActivityCategory
    category_taxonomy_version: CategoryTaxonomyVersion
    window_start: AwareDatetime
    window_end: AwareDatetime
    observed_duration_seconds: int = Field(ge=0, le=86_400)
    opening_count: int | None = Field(default=None, ge=0, le=10_000)
    coverage_complete: bool | None = None

    @model_validator(mode="after")
    def window_must_be_valid(self) -> "UsageMetricCreate":
        if self.window_end <= self.window_start:
            raise ValueError("window_end must be later than window_start")
        window_seconds = (self.window_end - self.window_start).total_seconds()
        if window_seconds > 86_400:
            raise ValueError("the metric window cannot exceed 24 hours")
        if self.observed_duration_seconds > window_seconds + 1:
            raise ValueError("observed_duration_seconds cannot exceed the metric window")
        now_timestamp = datetime.now(UTC).timestamp()
        latest_allowed = now_timestamp + settings.metric_max_clock_skew_seconds
        if self.window_end.timestamp() > latest_allowed:
            raise ValueError("window_end is too far in the future")
        if self.capture_context is not None and self.window_end.timestamp() > now_timestamp:
            raise ValueError("versioned capture must have ended")
        if self.intention_id is not None and self.focus_session_id is not None:
            raise ValueError("provide at most one detection context")
        if self.capture_context in {"general_usage_v1", "unknown_v1"} and (
            self.intention_id is not None or self.focus_session_id is not None
        ):
            raise ValueError("general or unknown capture cannot reference a focus or intention")
        if self.capture_context == "focus_work_v1" and self.focus_session_id is None:
            raise ValueError("focus_work_v1 requires focus_session_id")
        if self.capture_context is not None and self.observed_duration_seconds > window_seconds:
            raise ValueError("versioned capture duration cannot exceed the metric window")
        return self


class UsageMetricRead(ApiSchema):
    id: UUID
    client_metric_id: UUID
    intention_id: UUID | None
    focus_session_id: UUID | None
    guiding_intention_id: UUID | None
    context_type: DetectionContextType
    declared_category: ActivityCategory | None
    observed_category: ActivityCategory
    category_taxonomy_version: CategoryTaxonomyVersion
    window_start: datetime
    window_end: datetime
    window_duration_seconds: int
    observed_duration_seconds: int
    planned_duration_seconds: int | None
    opening_count: int | None
    coverage_complete: bool | None = None
    strategy_name: str
    strategy_version: str
    divergence_detected: bool
    detection_score: float
    detection_reason: str
    created_at: datetime


class RecommendedAction(ApiSchema):
    kind: Literal["open_exercise"]
    exercise_id: Literal["screenBreak", "breathing"]


class InterventionDelivery(ApiSchema):
    """Short eligibility snapshot, never a delivery receipt or an offline lease."""

    contract_version: Literal["intervention-delivery-v1"] = "intervention-delivery-v1"
    channel: Literal["in_app", "android"]
    occurrence_key: str
    checked_at: datetime
    expires_at: datetime


class RequestedInterventionCreate(ApiSchema):
    client_request_id: UUID
    statement_key: str = Field(min_length=1, max_length=64)

    @field_validator("statement_key")
    @classmethod
    def validate_statement_key(cls, value: str) -> str:
        if value not in PRESET_MESSAGES:
            raise ValueError("Unknown intention preset")
        return value


class InterventionRead(ApiSchema):
    id: UUID
    intention_id: UUID | None
    usage_metric_id: UUID
    strategy_name: str
    strategy_version: str
    score: float
    reason_code: str
    message: str
    explanation: str
    status: InterventionStatus
    generated_at: datetime
    responded_at: datetime | None
    postponed_until: datetime | None
    recommended_action: RecommendedAction | None = None
    delivery: InterventionDelivery | None = Field(
        default=None,
        description="Only eligible GETs attach a snapshot; history and metric replays do not.",
    )

    @model_validator(mode="after")
    def derive_recommended_action(self) -> "InterventionRead":
        if self.strategy_name == MANUAL_STRATEGY and self.reason_code.startswith(
            MANUAL_PREFIX
        ):
            preset = self.reason_code.removeprefix(MANUAL_PREFIX)
            if preset in PRESET_MESSAGES:
                requested_exercise = recommended_exercise(preset)
                self.recommended_action = RecommendedAction(
                    kind="open_exercise",
                    exercise_id=(
                        "screenBreak" if requested_exercise == "screenBreak" else "breathing"
                    ),
                )
            return self
        # Stable, server-owned catalog IDs. No client navigation or new columns.
        if self.strategy_name == "rules" and self.strategy_version == "rules-general-v1":
            exercise = {
                "recreational_daily_limit_reached": "screenBreak",
                "rest_usage_minimum_reached": "breathing",
            }.get(self.reason_code)
            if exercise == "screenBreak":
                self.recommended_action = RecommendedAction(
                    kind="open_exercise", exercise_id="screenBreak"
                )
            elif exercise == "breathing":
                self.recommended_action = RecommendedAction(
                    kind="open_exercise", exercise_id="breathing"
                )
        return self


class UsageMetricResult(ApiSchema):
    metric: UsageMetricRead
    intervention: InterventionRead | None
    replayed: bool


class InterventionResponse(ApiSchema):
    client_response_id: UUID
    action: Literal[
        InterventionStatus.ACCEPTED,
        InterventionStatus.POSTPONED,
        InterventionStatus.DISMISSED,
        InterventionStatus.REJECTED,
        InterventionStatus.INTENTIONAL_USE,
    ]
    postponed_until: AwareDatetime | None = None

    @model_validator(mode="after")
    def postponement_is_consistent(self) -> "InterventionResponse":
        if self.action == InterventionStatus.POSTPONED:
            if self.postponed_until is None:
                raise ValueError("postponed_until is required when action is postponed")
        elif self.postponed_until is not None:
            raise ValueError("postponed_until is only valid when action is postponed")

        return self


class FeedbackCreate(ApiSchema):
    rating: FeedbackRating
    false_positive: bool = False


class FeedbackRead(ApiSchema):
    id: UUID
    intervention_id: UUID
    rating: FeedbackRating
    false_positive: bool
    created_at: datetime


class InterventionResponseEventRead(ApiSchema):
    id: UUID
    client_response_id: UUID
    intervention_id: UUID
    action: InterventionStatus
    responded_at: datetime
    postponed_until: datetime | None


class InterventionPreferenceUpdate(ApiSchema):
    paused_until: AwareDatetime | None = None
    quiet_start: time | None = None
    quiet_end: time | None = None
    time_zone: str = Field(default="UTC", min_length=1, max_length=64)
    max_per_24_hours: int = Field(
        default=DEFAULT_INTERVENTION_LIMIT,
        ge=0,
        le=20,
        description=(
            "Global maximum in a rolling 24-hour window. Presets: frequent=4, balanced=2, "
            "calm=1; 0 disables generation. Legacy inputs up to 20 are accepted and capped "
            "at 4. A submitted 4 means 4, never implicitly balanced."
        ),
    )
    suggestions_enabled: bool = Field(default=True, strict=True)
    intention_deviation_enabled: bool = Field(default=True, strict=True)
    support_style: Literal["brief", "reflective", "practical", "disabled"] = "brief"
    notifications_enabled: bool = Field(default=False, strict=True)
    recreational_daily_limit_seconds: int | None = Field(default=None, ge=1, le=86400, strict=True)
    rest_start: time | None = None
    rest_end: time | None = None
    rest_minimum_usage_seconds: int | None = Field(default=None, ge=1, le=86400, strict=True)

    @field_validator("max_per_24_hours")
    @classmethod
    def cap_frequency(cls, value: int) -> int:
        return effective_intervention_limit(value)

    @field_validator("quiet_start", "quiet_end", "rest_start", "rest_end")
    @classmethod
    def quiet_times_must_be_local(cls, value: time | None) -> time | None:
        if value is not None and value.tzinfo is not None:
            raise ValueError("quiet hours must not include UTC offsets; use time_zone")
        return value

    @model_validator(mode="after")
    def quiet_period_and_zone_are_valid(self) -> "InterventionPreferenceUpdate":
        if (self.quiet_start is None) != (self.quiet_end is None):
            raise ValueError("quiet_start and quiet_end must be provided together")
        rest = (self.rest_start, self.rest_end, self.rest_minimum_usage_seconds)
        if any(value is not None for value in rest):
            if any(value is None for value in rest) or self.rest_start == self.rest_end:
                raise ValueError("rest requires distinct start/end and minimum observed seconds")

        try:
            ZoneInfo(self.time_zone)
        except ZoneInfoNotFoundError as exc:
            raise ValueError("time_zone must be a valid IANA time zone") from exc

        return self


class InterventionPreferencePatch(InterventionPreferenceUpdate):
    @model_validator(mode="after")
    def quiet_period_and_zone_are_valid(self) -> "InterventionPreferencePatch":
        # Validate the pair against persisted values after merging under the profile lock.
        try:
            ZoneInfo(self.time_zone)
        except ZoneInfoNotFoundError as exc:
            raise ValueError("time_zone must be a valid IANA time zone") from exc
        return self


class GeneralUsageCaptureCapability(ApiSchema):
    supported: Literal[True] = True
    enabled: bool = Field(default_factory=lambda: settings.general_usage_capture_enabled)


class InterventionPreferenceRead(ApiSchema):
    paused_until: datetime | None
    quiet_start: time | None
    quiet_end: time | None
    time_zone: str
    max_per_24_hours: int
    suggestions_enabled: bool
    intention_deviation_enabled: bool
    support_style: str
    notifications_enabled: bool
    recreational_daily_limit_seconds: int | None = None
    rest_start: time | None = None
    rest_end: time | None = None
    rest_minimum_usage_seconds: int | None = None
    general_rules_valid_from: datetime | None = None
    updated_at: datetime
    general_usage_capture: GeneralUsageCaptureCapability = Field(
        default_factory=GeneralUsageCaptureCapability,
        description="Server support and operational flag only; not consent or device availability.",
    )

    @field_validator("max_per_24_hours")
    @classmethod
    def effective_frequency(cls, value: int) -> int:
        return effective_intervention_limit(value)


class ConsentEventCreate(ApiSchema):
    client_event_id: UUID | None = None
    consent_type: ConsentType
    action: ConsentAction
    notice_version: str = Field(min_length=1, max_length=30)
    # Version of the notice bundled with the client, not negotiated from GET /consents.
    presented_notice_version: str | None = Field(
        default=None,
        min_length=1,
        max_length=30,
        description=(
            "Version bundled with the notice actually presented by the client, never copied "
            "from required_notice_version. Required for wellbeing and expanded usage grants, "
            "including idempotent replays. Not required for revocation."
        ),
    )

    @model_validator(mode="after")
    def action_matches_consent_type(self) -> Self:
        if self.consent_type == ConsentType.PRIVACY_NOTICE:
            if self.action != ConsentAction.ACKNOWLEDGED:
                raise ValueError("privacy_notice only supports acknowledged")
        elif self.action not in {ConsentAction.GRANTED, ConsentAction.REVOKED}:
            raise ValueError("controlled consent only supports granted or revoked")
        return self


class ConsentEventRead(ApiSchema):
    id: UUID
    client_event_id: UUID | None = None
    consent_type: ConsentType
    action: ConsentAction
    notice_version: str
    occurred_at: datetime


class ConsentStateRead(ApiSchema):
    consent_type: ConsentType
    is_active: bool
    last_action: ConsentAction | None
    notice_version: str | None
    occurred_at: datetime | None
    required_notice_version: str
    is_current: bool


class DeletionResult(ApiSchema):
    receipt_id: UUID
    completed_at: datetime
    message: str


class WeeklySummary(ApiSchema):
    period_start: datetime
    period_end: datetime
    observed_usage_seconds: int
    focus_sessions_started: int
    focus_sessions_completed: int
    interventions_generated: int
    interventions_accepted: int
    intentional_use_responses: int
    feedback_false_positives: int
    data_note: str


class ExerciseRead(ApiSchema):
    id: str
    title: str
    duration_seconds: int
    instructions: list[str]
    disclaimer: str
