"""Create the anonymous MVP data model.

Revision ID: 20260829_0001
Revises:
Create Date: 2026-08-29
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20260829_0001"
down_revision: str | None = None
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "anonymous_profiles",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("improvement_areas", sa.JSON(), nullable=False),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_table(
        "deletion_receipts",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("requested_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_table(
        "anonymous_sessions",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("token_hash", sa.String(length=64), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("revoked_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_anonymous_sessions_profile_id", "anonymous_sessions", ["profile_id"])
    op.create_index(
        "ix_anonymous_sessions_token_hash", "anonymous_sessions", ["token_hash"], unique=True
    )
    op.create_table(
        "consent_events",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("consent_type", sa.String(length=50), nullable=False),
        sa.Column("action", sa.String(length=20), nullable=False),
        sa.Column("notice_version", sa.String(length=30), nullable=False),
        sa.Column("occurred_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_consent_events_profile_id", "consent_events", ["profile_id"])
    op.create_table(
        "intentions",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("title", sa.String(length=120), nullable=False),
        sa.Column("category", sa.String(length=50), nullable=False),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("status", sa.String(length=20), nullable=False),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_intentions_profile_id", "intentions", ["profile_id"])
    op.create_index("ix_intentions_profile_starts_at", "intentions", ["profile_id", "starts_at"])
    op.create_table(
        "intervention_preferences",
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("paused_until", sa.DateTime(timezone=True), nullable=True),
        sa.Column("quiet_start", sa.Time(), nullable=True),
        sa.Column("quiet_end", sa.Time(), nullable=True),
        sa.Column("time_zone", sa.String(length=64), nullable=False),
        sa.Column("max_per_24_hours", sa.Integer(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("profile_id"),
    )
    op.create_table(
        "focus_sessions",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("intention_id", sa.Uuid(), nullable=True),
        sa.Column("activity", sa.String(length=120), nullable=False),
        sa.Column("planned_duration_seconds", sa.Integer(), nullable=False),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ended_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("outcome", sa.String(length=20), nullable=False),
        sa.ForeignKeyConstraint(["intention_id"], ["intentions.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_focus_sessions_intention_id", "focus_sessions", ["intention_id"])
    op.create_index("ix_focus_sessions_profile_id", "focus_sessions", ["profile_id"])
    op.create_index(
        "ix_focus_sessions_profile_started_at",
        "focus_sessions",
        ["profile_id", "started_at"],
    )
    op.create_table(
        "usage_metrics",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("intention_id", sa.Uuid(), nullable=True),
        sa.Column("activity_category", sa.String(length=50), nullable=False),
        sa.Column("window_start", sa.DateTime(timezone=True), nullable=False),
        sa.Column("window_end", sa.DateTime(timezone=True), nullable=False),
        sa.Column("observed_duration_seconds", sa.Integer(), nullable=False),
        sa.Column("expected_duration_seconds", sa.Integer(), nullable=True),
        sa.Column("opening_count", sa.Integer(), nullable=True),
        sa.Column("strategy_name", sa.String(length=50), nullable=False),
        sa.Column("strategy_version", sa.String(length=50), nullable=False),
        sa.Column("divergence_detected", sa.Boolean(), nullable=False),
        sa.Column("detection_score", sa.Float(), nullable=False),
        sa.Column("detection_reason", sa.String(length=80), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["intention_id"], ["intentions.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_usage_metrics_intention_id", "usage_metrics", ["intention_id"])
    op.create_index("ix_usage_metrics_profile_id", "usage_metrics", ["profile_id"])
    op.create_index(
        "ix_usage_metrics_profile_window_end",
        "usage_metrics",
        ["profile_id", "window_end"],
    )
    op.create_table(
        "interventions",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("intention_id", sa.Uuid(), nullable=True),
        sa.Column("usage_metric_id", sa.Uuid(), nullable=False),
        sa.Column("strategy_name", sa.String(length=50), nullable=False),
        sa.Column("strategy_version", sa.String(length=50), nullable=False),
        sa.Column("score", sa.Float(), nullable=False),
        sa.Column("reason_code", sa.String(length=80), nullable=False),
        sa.Column("message", sa.String(length=280), nullable=False),
        sa.Column("explanation", sa.String(length=500), nullable=False),
        sa.Column("status", sa.String(length=30), nullable=False),
        sa.Column("generated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("responded_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("postponed_until", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["intention_id"], ["intentions.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["usage_metric_id"], ["usage_metrics.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("usage_metric_id"),
    )
    op.create_index("ix_interventions_intention_id", "interventions", ["intention_id"])
    op.create_index("ix_interventions_profile_id", "interventions", ["profile_id"])
    op.create_index(
        "ix_interventions_profile_generated_at",
        "interventions",
        ["profile_id", "generated_at"],
    )
    op.create_table(
        "intervention_feedback",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("intervention_id", sa.Uuid(), nullable=False),
        sa.Column("rating", sa.String(length=20), nullable=False),
        sa.Column("false_positive", sa.Boolean(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["intervention_id"], ["interventions.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("intervention_id"),
    )
    op.create_index("ix_intervention_feedback_profile_id", "intervention_feedback", ["profile_id"])
    op.create_index(
        "ix_feedback_profile_created_at",
        "intervention_feedback",
        ["profile_id", "created_at"],
    )


def downgrade() -> None:
    op.drop_index("ix_feedback_profile_created_at", table_name="intervention_feedback")
    op.drop_index("ix_intervention_feedback_profile_id", table_name="intervention_feedback")
    op.drop_table("intervention_feedback")
    op.drop_index("ix_interventions_profile_generated_at", table_name="interventions")
    op.drop_index("ix_interventions_profile_id", table_name="interventions")
    op.drop_index("ix_interventions_intention_id", table_name="interventions")
    op.drop_table("interventions")
    op.drop_index("ix_usage_metrics_profile_window_end", table_name="usage_metrics")
    op.drop_index("ix_usage_metrics_profile_id", table_name="usage_metrics")
    op.drop_index("ix_usage_metrics_intention_id", table_name="usage_metrics")
    op.drop_table("usage_metrics")
    op.drop_index("ix_focus_sessions_profile_started_at", table_name="focus_sessions")
    op.drop_index("ix_focus_sessions_profile_id", table_name="focus_sessions")
    op.drop_index("ix_focus_sessions_intention_id", table_name="focus_sessions")
    op.drop_table("focus_sessions")
    op.drop_table("intervention_preferences")
    op.drop_index("ix_intentions_profile_starts_at", table_name="intentions")
    op.drop_index("ix_intentions_profile_id", table_name="intentions")
    op.drop_table("intentions")
    op.drop_index("ix_consent_events_profile_id", table_name="consent_events")
    op.drop_table("consent_events")
    op.drop_index("ix_anonymous_sessions_token_hash", table_name="anonymous_sessions")
    op.drop_index("ix_anonymous_sessions_profile_id", table_name="anonymous_sessions")
    op.drop_table("anonymous_sessions")
    op.drop_table("deletion_receipts")
    op.drop_table("anonymous_profiles")
