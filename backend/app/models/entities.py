from __future__ import annotations

from datetime import datetime, time
from typing import TYPE_CHECKING
from uuid import UUID, uuid4

from sqlalchemy import (
    JSON,
    BigInteger,
    Boolean,
    CheckConstraint,
    DateTime,
    Enum,
    Float,
    ForeignKey,
    ForeignKeyConstraint,
    Index,
    Integer,
    String,
    Time,
    UniqueConstraint,
    Uuid,
    text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base, TimestampMixin, utc_now
from app.domain.enums import (
    ConsentAction,
    ConsentType,
    DetectionContextType,
    FeedbackRating,
    FocusOutcome,
    GuidingIntentionArea,
    GuidingStatementKind,
    IntentionStatus,
    InterventionStatus,
    SuggestionFrequency,
)
from app.domain.intervention_frequency import DEFAULT_INTERVENTION_LIMIT

if TYPE_CHECKING:
    from app.models.goals import Goal
    from app.models.habits import Habit


class AnonymousProfile(TimestampMixin, Base):
    __tablename__ = "anonymous_profiles"

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    display_name: Mapped[str | None] = mapped_column(String(40), nullable=True)
    improvement_areas: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    goals: Mapped[list[Goal]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    habits: Mapped[list[Habit]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )

    sessions: Mapped[list[AnonymousSession]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    intentions: Mapped[list[Intention]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    guiding_intentions: Mapped[list[GuidingIntention]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    focus_sessions: Mapped[list[FocusSession]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    usage_metrics: Mapped[list[UsageMetric]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    interventions: Mapped[list[Intervention]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    feedback: Mapped[list[InterventionFeedback]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    intervention_responses: Mapped[list[InterventionResponseEvent]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    consent_events: Mapped[list[ConsentEvent]] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )
    intervention_preference: Mapped[InterventionPreference | None] = relationship(
        back_populates="profile", cascade="all, delete-orphan", passive_deletes=True
    )


class AnonymousSession(Base):
    __tablename__ = "anonymous_sessions"

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), index=True, nullable=False
    )
    token_hash: Mapped[str] = mapped_column(String(64), unique=True, index=True, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    profile: Mapped[AnonymousProfile] = relationship(back_populates="sessions")


class RateLimitBucket(Base):
    __tablename__ = "rate_limit_buckets"
    __table_args__ = (
        CheckConstraint(
            "requests >= 1",
            name="ck_rate_limit_requests_positive",
        ),
        Index(
            "ix_rate_limit_buckets_window_start",
            "window_start",
        ),
    )

    scope: Mapped[str] = mapped_column(
        String(40),
        primary_key=True,
    )
    subject_digest: Mapped[str] = mapped_column(
        String(64),
        primary_key=True,
    )
    window_start: Mapped[int] = mapped_column(
        BigInteger,
        nullable=False,
    )
    requests: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
    )


class Intention(TimestampMixin, Base):
    __tablename__ = "intentions"
    __table_args__ = (Index("ix_intentions_profile_starts_at", "profile_id", "starts_at"),)

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), index=True, nullable=False
    )
    category: Mapped[str] = mapped_column(String(50), nullable=False)
    category_taxonomy_version: Mapped[str] = mapped_column(String(40), nullable=False)
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ends_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    status: Mapped[IntentionStatus] = mapped_column(
        Enum(IntentionStatus, native_enum=False, length=20),
        default=IntentionStatus.PLANNED,
        nullable=False,
    )

    profile: Mapped[AnonymousProfile] = relationship(back_populates="intentions")
    usage_metrics: Mapped[list[UsageMetric]] = relationship(back_populates="intention")


class GuidingIntention(TimestampMixin, Base):
    """Personal direction; never a substitute for the detector's technical Intention."""

    __tablename__ = "guiding_intentions"
    __table_args__ = (
        UniqueConstraint("id", "profile_id", name="uq_guiding_id_profile"),
        UniqueConstraint(
            "profile_id", "client_guiding_intention_id", name="uq_guiding_profile_client"
        ),
        Index("ix_guiding_profile_started_at", "profile_id", "started_at"),
        Index(
            "uq_guiding_profile_current",
            "profile_id",
            unique=True,
            postgresql_where=text("ended_at IS NULL"),
            sqlite_where=text("ended_at IS NULL"),
        ),
        CheckConstraint(
            "ended_at IS NULL OR ended_at > started_at", name="ck_guiding_valid_interval"
        ),
        CheckConstraint(
            "(statement_kind = 'preset' AND statement_key IS NOT NULL) OR "
            "(statement_kind = 'custom_local' AND statement_key IS NULL)",
            name="ck_guiding_statement_kind_key",
        ),
        CheckConstraint(
            "statement_key IS NULL OR length(statement_key) BETWEEN 1 AND 64",
            name="ck_guiding_statement_key_length",
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_guiding_intention_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), index=True, nullable=False
    )
    area: Mapped[GuidingIntentionArea] = mapped_column(
        Enum(
            GuidingIntentionArea,
            native_enum=False,
            create_constraint=True,
            values_callable=lambda enum: [value.value for value in enum],
            name="guiding_area",
            length=30,
        ),
        nullable=False,
    )
    statement_kind: Mapped[GuidingStatementKind] = mapped_column(
        Enum(
            GuidingStatementKind,
            native_enum=False,
            create_constraint=True,
            values_callable=lambda enum: [value.value for value in enum],
            name="guiding_statement_kind",
            length=20,
        ),
        nullable=False,
    )
    statement_key: Mapped[str | None] = mapped_column(String(64))
    suggestion_frequency: Mapped[SuggestionFrequency] = mapped_column(
        Enum(
            SuggestionFrequency,
            native_enum=False,
            create_constraint=True,
            values_callable=lambda enum: [value.value for value in enum],
            name="guiding_suggestion_frequency",
            length=20,
        ),
        nullable=False,
    )
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    profile: Mapped[AnonymousProfile] = relationship(back_populates="guiding_intentions")
    usage_metrics: Mapped[list[UsageMetric]] = relationship(
        back_populates="guiding_intention", passive_deletes=True
    )


class FocusSession(Base):
    __tablename__ = "focus_sessions"
    __table_args__ = (
        UniqueConstraint("id", "profile_id", name="uq_focus_id_profile"),
        ForeignKeyConstraint(
            ["goal_task_id", "profile_id"],
            ["goal_tasks.id", "goal_tasks.profile_id"],
            name="fk_focus_owned_task",
            ondelete="NO ACTION",
        ),
        ForeignKeyConstraint(
            ["agenda_item_id", "profile_id"],
            ["agenda_items.id", "agenda_items.profile_id"],
            name="fk_focus_owned_agenda",
            ondelete="NO ACTION",
        ),
        CheckConstraint(
            "goal_task_id IS NULL OR agenda_item_id IS NULL", name="ck_focus_single_source"
        ),
        CheckConstraint(
            "timing_version IS NULL OR timing_version IN ('focus-v1', 'legacy-partial')",
            name="ck_focus_timing_version",
        ),
        Index(
            "ix_focus_sessions_profile_started_at",
            "profile_id",
            "started_at",
        ),
        UniqueConstraint(
            "profile_id",
            "client_focus_id",
            name="uq_focus_profile_client_focus_id",
        ),
        Index(
            "uq_focus_profile_active",
            "profile_id",
            unique=True,
            postgresql_where=text("outcome = 'ACTIVE'"),
            sqlite_where=text("outcome = 'ACTIVE'"),
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), index=True, nullable=False
    )
    client_focus_id: Mapped[UUID] = mapped_column(
        Uuid,
        default=uuid4,
        nullable=False,
    )
    intention_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("intentions.id", ondelete="SET NULL"), index=True
    )
    category: Mapped[str] = mapped_column(String(50), nullable=False)
    category_taxonomy_version: Mapped[str] = mapped_column(String(40), nullable=False)
    planned_duration_seconds: Mapped[int] = mapped_column(Integer, nullable=False)
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    goal_task_id: Mapped[UUID | None] = mapped_column(Uuid)
    agenda_item_id: Mapped[UUID | None] = mapped_column(Uuid)
    timing_version: Mapped[str | None] = mapped_column(String(20))
    outcome: Mapped[FocusOutcome] = mapped_column(
        Enum(FocusOutcome, native_enum=False, length=20),
        default=FocusOutcome.ACTIVE,
        nullable=False,
    )

    profile: Mapped[AnonymousProfile] = relationship(back_populates="focus_sessions")
    usage_metrics: Mapped[list[UsageMetric]] = relationship(back_populates="focus_session")


class FocusEvent(Base):
    __tablename__ = "focus_events"
    __table_args__ = (
        ForeignKeyConstraint(
            ["focus_session_id", "profile_id"],
            ["focus_sessions.id", "focus_sessions.profile_id"],
            name="fk_focus_event_owned_session",
            ondelete="CASCADE",
        ),
        UniqueConstraint("profile_id", "client_event_id", name="uq_focus_event_profile_client"),
        UniqueConstraint("focus_session_id", "sequence", name="uq_focus_event_sequence"),
        CheckConstraint("sequence >= 1", name="ck_focus_event_sequence"),
        CheckConstraint(
            "action IN ('start', 'pause', 'resume', 'start_rest', 'end_rest', "
            "'completed', 'abandoned')",
            name="ck_focus_event_action",
        ),
        CheckConstraint(
            "phase_after IN ('work', 'paused_work', 'rest', 'paused_rest', 'ended')",
            name="ck_focus_event_phase",
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), nullable=False
    )
    focus_session_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    client_event_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    sequence: Mapped[int] = mapped_column(Integer, nullable=False)
    action: Mapped[str] = mapped_column(String(20), nullable=False)
    phase_after: Mapped[str] = mapped_column(String(20), nullable=False)
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    received_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )
    payload_fingerprint: Mapped[str] = mapped_column(String(64), nullable=False)


class UsageMetric(Base):
    __tablename__ = "usage_metrics"
    __table_args__ = (
        UniqueConstraint("profile_id", "client_metric_id", name="uq_metric_profile_client"),
        Index("ix_usage_metrics_profile_window_end", "profile_id", "window_end"),
        CheckConstraint(
            "(feature_version IS NULL AND feature_snapshot IS NULL "
            "AND feature_exclusion_reason IS NULL) OR "
            "(feature_version IS NOT NULL AND length(feature_version) > 0 AND "
            "((feature_snapshot IS NOT NULL AND feature_exclusion_reason IS NULL) OR "
            "(feature_snapshot IS NULL AND feature_exclusion_reason IS NOT NULL "
            "AND feature_exclusion_reason IN "
            "('invalid_context', 'unsupported_taxonomy', 'invalid_features'))))",
            name="ck_metric_feature_snapshot_state",
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_metric_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), index=True, nullable=False
    )
    intention_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("intentions.id", ondelete="SET NULL"), index=True
    )
    focus_session_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("focus_sessions.id", ondelete="SET NULL"), index=True
    )
    guiding_intention_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("guiding_intentions.id", ondelete="SET NULL"), index=True
    )
    context_type: Mapped[DetectionContextType] = mapped_column(
        Enum(DetectionContextType, native_enum=False, length=20), nullable=False
    )
    declared_category: Mapped[str | None] = mapped_column(String(50))
    observed_category: Mapped[str] = mapped_column(String(50), nullable=False)
    category_taxonomy_version: Mapped[str] = mapped_column(String(40), nullable=False)
    window_start: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    window_end: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    window_duration_seconds: Mapped[int] = mapped_column(Integer, nullable=False)
    observed_duration_seconds: Mapped[int] = mapped_column(Integer, nullable=False)
    coverage_complete: Mapped[bool | None] = mapped_column(Boolean)
    planned_duration_seconds: Mapped[int | None] = mapped_column(Integer)
    opening_count: Mapped[int | None] = mapped_column(Integer)
    payload_fingerprint: Mapped[str] = mapped_column(String(64), nullable=False)
    strategy_name: Mapped[str] = mapped_column(String(50), nullable=False)
    strategy_version: Mapped[str] = mapped_column(String(50), nullable=False)
    divergence_detected: Mapped[bool] = mapped_column(Boolean, nullable=False)
    detection_score: Mapped[float] = mapped_column(Float, nullable=False)
    detection_reason: Mapped[str] = mapped_column(String(80), nullable=False)
    feature_version: Mapped[str | None] = mapped_column(String(50))
    feature_snapshot: Mapped[dict[str, str | int | float] | None] = mapped_column(
        JSON(none_as_null=True)
    )
    feature_exclusion_reason: Mapped[str | None] = mapped_column(String(40))
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )

    profile: Mapped[AnonymousProfile] = relationship(back_populates="usage_metrics")
    intention: Mapped[Intention | None] = relationship(back_populates="usage_metrics")
    focus_session: Mapped[FocusSession | None] = relationship(back_populates="usage_metrics")
    guiding_intention: Mapped[GuidingIntention | None] = relationship(
        back_populates="usage_metrics"
    )
    intervention: Mapped[Intervention | None] = relationship(back_populates="usage_metric")


class Intervention(Base):
    __tablename__ = "interventions"
    __table_args__ = (
        Index("ix_interventions_profile_generated_at", "profile_id", "generated_at"),
        UniqueConstraint("id", "profile_id", name="uq_intervention_id_profile"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), index=True, nullable=False
    )
    intention_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("intentions.id", ondelete="SET NULL"), index=True
    )
    usage_metric_id: Mapped[UUID] = mapped_column(
        ForeignKey("usage_metrics.id", ondelete="CASCADE"), unique=True, nullable=False
    )
    strategy_name: Mapped[str] = mapped_column(String(50), nullable=False)
    strategy_version: Mapped[str] = mapped_column(String(50), nullable=False)
    score: Mapped[float] = mapped_column(Float, nullable=False)
    reason_code: Mapped[str] = mapped_column(String(80), nullable=False)
    message: Mapped[str] = mapped_column(String(280), nullable=False)
    explanation: Mapped[str] = mapped_column(String(500), nullable=False)
    status: Mapped[InterventionStatus] = mapped_column(
        Enum(InterventionStatus, native_enum=False, length=30),
        default=InterventionStatus.PENDING,
        nullable=False,
    )
    generated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )
    responded_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    postponed_until: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    profile: Mapped[AnonymousProfile] = relationship(back_populates="interventions")
    usage_metric: Mapped[UsageMetric] = relationship(back_populates="intervention")
    feedback: Mapped[InterventionFeedback | None] = relationship(
        back_populates="intervention", cascade="all, delete-orphan", passive_deletes=True
    )
    responses: Mapped[list[InterventionResponseEvent]] = relationship(
        back_populates="intervention", cascade="all, delete-orphan", passive_deletes=True
    )


class InterventionResponseEvent(Base):
    __tablename__ = "intervention_response_events"
    __table_args__ = (
        CheckConstraint("action <> 'PENDING'", name="ck_response_action_not_pending"),
        UniqueConstraint(
            "profile_id",
            "client_response_id",
            name="uq_response_profile_client_response_id",
        ),
        Index("ix_response_intervention_responded_at", "intervention_id", "responded_at"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"),
        index=True,
        nullable=False,
    )
    client_response_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    intervention_id: Mapped[UUID] = mapped_column(
        ForeignKey("interventions.id", ondelete="CASCADE"), nullable=False
    )
    action: Mapped[InterventionStatus] = mapped_column(
        Enum(InterventionStatus, native_enum=False, length=30), nullable=False
    )
    responded_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )
    postponed_until: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    profile: Mapped[AnonymousProfile] = relationship(back_populates="intervention_responses")
    intervention: Mapped[Intervention] = relationship(back_populates="responses")


class InterventionFeedback(Base):
    __tablename__ = "intervention_feedback"
    __table_args__ = (
        UniqueConstraint("intervention_id"),
        Index("ix_feedback_profile_created_at", "profile_id", "created_at"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), index=True, nullable=False
    )
    intervention_id: Mapped[UUID] = mapped_column(
        ForeignKey("interventions.id", ondelete="CASCADE"), nullable=False
    )
    rating: Mapped[FeedbackRating] = mapped_column(
        Enum(FeedbackRating, native_enum=False, length=20), nullable=False
    )
    false_positive: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )

    profile: Mapped[AnonymousProfile] = relationship(back_populates="feedback")
    intervention: Mapped[Intervention] = relationship(back_populates="feedback")


class InterventionPreference(Base):
    __tablename__ = "intervention_preferences"
    __table_args__ = (
        CheckConstraint(
            "support_style IN ('brief', 'reflective', 'practical', 'disabled')",
            name="ck_preference_support_style",
        ),
        CheckConstraint(
            "recreational_daily_limit_seconds IS NULL OR "
            "recreational_daily_limit_seconds BETWEEN 1 AND 86400",
            name="ck_preference_recreational_limit",
        ),
        CheckConstraint(
            "(rest_start IS NULL AND rest_end IS NULL AND rest_minimum_usage_seconds IS NULL) OR "
            "(rest_start IS NOT NULL AND rest_end IS NOT NULL AND rest_start <> rest_end AND "
            "rest_minimum_usage_seconds IS NOT NULL AND "
            "rest_minimum_usage_seconds BETWEEN 1 AND 86400)",
            name="ck_preference_rest_configuration",
        ),
    )

    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), primary_key=True
    )
    paused_until: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    quiet_start: Mapped[time | None] = mapped_column(Time(timezone=False))
    quiet_end: Mapped[time | None] = mapped_column(Time(timezone=False))
    time_zone: Mapped[str] = mapped_column(String(64), default="UTC", nullable=False)
    max_per_24_hours: Mapped[int] = mapped_column(
        Integer, default=DEFAULT_INTERVENTION_LIMIT, nullable=False
    )
    suggestions_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    intention_deviation_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    support_style: Mapped[str] = mapped_column(String(20), default="brief", nullable=False)
    notifications_enabled: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    recreational_daily_limit_seconds: Mapped[int | None] = mapped_column(Integer)
    rest_start: Mapped[time | None] = mapped_column(Time(timezone=False))
    rest_end: Mapped[time | None] = mapped_column(Time(timezone=False))
    rest_minimum_usage_seconds: Mapped[int | None] = mapped_column(Integer)
    general_rules_valid_from: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, onupdate=utc_now, nullable=False
    )

    profile: Mapped[AnonymousProfile] = relationship(back_populates="intervention_preference")


class ConsentEvent(Base):
    __tablename__ = "consent_events"
    __table_args__ = (
        UniqueConstraint("profile_id", "client_event_id", name="uq_consent_profile_client"),
        CheckConstraint(
            "consent_type IN ('PRIVACY_NOTICE', 'USAGE_METRICS_PROCESSING', 'MODEL_TRAINING', "
            "'WELLBEING_HISTORY')",
            name="ck_consent_type_controlled",
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_event_id: Mapped[UUID | None] = mapped_column(Uuid)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), index=True, nullable=False
    )
    consent_type: Mapped[ConsentType] = mapped_column(
        Enum(ConsentType, native_enum=False, length=50), nullable=False
    )
    action: Mapped[ConsentAction] = mapped_column(
        Enum(ConsentAction, native_enum=False, length=20), nullable=False
    )
    notice_version: Mapped[str] = mapped_column(String(30), nullable=False)
    occurred_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )

    profile: Mapped[AnonymousProfile] = relationship(back_populates="consent_events")


class DeletionReceipt(Base):
    __tablename__ = "deletion_receipts"

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    recovery_key_hash: Mapped[str | None] = mapped_column(String(64), unique=True, index=True)
    subject_digest: Mapped[str | None] = mapped_column(String(64), unique=True, index=True)
    requested_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )
    completed_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )
