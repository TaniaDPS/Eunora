"""Harden privacy, detection context, idempotency, and response history.

Revision ID: 20260829_0002
Revises: 20260829_0001
Create Date: 2026-08-29
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op
from app.db.legacy_categories import (
    LEGACY_COLUMNS,
    TAXONOMY_VERSION,
    guard_intention_titles,
    lock_category_tables,
    normalize_categories,
    validate_categories,
)

revision: str = "20260829_0002"
down_revision: str | None = "20260829_0001"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _guard_free_text_removal() -> None:
    guard_intention_titles(op.get_bind())


def _guard_consent_types() -> None:
    connection = op.get_bind()
    unknown_count = connection.scalar(
        sa.text(
            "SELECT count(*) FROM consent_events "
            "WHERE consent_type NOT IN "
            "('privacy_notice', 'usage_metrics_processing', 'model_training')"
        )
    )
    if (unknown_count or 0) > 0:
        raise RuntimeError(
            "Migration stopped because consent_events contains uncontrolled consent types."
        )


def upgrade() -> None:
    if op.get_context().as_sql:
        raise RuntimeError(
            "Category migration requires live PostgreSQL validation; offline SQL is unsafe"
        )
    connection = op.get_bind()
    lock_category_tables(connection)
    _guard_free_text_removal()
    _guard_consent_types()
    validate_categories(connection, LEGACY_COLUMNS)
    normalize_categories(connection, LEGACY_COLUMNS)

    op.add_column(
        "intentions",
        sa.Column(
            "category_taxonomy_version",
            sa.String(length=40),
            server_default=TAXONOMY_VERSION,
            nullable=False,
        ),
    )
    op.alter_column("intentions", "category_taxonomy_version", server_default=None)
    op.drop_column("intentions", "title")

    op.alter_column(
        "focus_sessions",
        "activity",
        new_column_name="category",
        existing_type=sa.String(length=120),
        type_=sa.String(length=50),
        existing_nullable=False,
    )
    op.add_column(
        "focus_sessions",
        sa.Column(
            "category_taxonomy_version",
            sa.String(length=40),
            server_default=TAXONOMY_VERSION,
            nullable=False,
        ),
    )
    op.alter_column("focus_sessions", "category_taxonomy_version", server_default=None)

    op.alter_column("usage_metrics", "activity_category", new_column_name="observed_category")
    op.alter_column(
        "usage_metrics",
        "expected_duration_seconds",
        new_column_name="planned_duration_seconds",
    )
    op.add_column(
        "usage_metrics",
        sa.Column(
            "client_metric_id",
            sa.Uuid(),
            server_default=sa.text("gen_random_uuid()"),
            nullable=False,
        ),
    )
    op.add_column("usage_metrics", sa.Column("focus_session_id", sa.Uuid(), nullable=True))
    op.add_column(
        "usage_metrics",
        sa.Column("context_type", sa.String(length=20), server_default="NONE", nullable=False),
    )
    op.add_column(
        "usage_metrics", sa.Column("declared_category", sa.String(length=50), nullable=True)
    )
    op.add_column(
        "usage_metrics",
        sa.Column(
            "category_taxonomy_version",
            sa.String(length=40),
            server_default=TAXONOMY_VERSION,
            nullable=False,
        ),
    )
    op.add_column(
        "usage_metrics", sa.Column("window_duration_seconds", sa.Integer(), nullable=True)
    )
    op.add_column(
        "usage_metrics", sa.Column("payload_fingerprint", sa.String(length=64), nullable=True)
    )
    op.execute(
        sa.text(
            "UPDATE usage_metrics SET "
            "window_duration_seconds = EXTRACT(EPOCH FROM (window_end - window_start))::integer, "
            "payload_fingerprint = md5(id::text) || md5(id::text)"
        )
    )
    op.execute(
        sa.text(
            "UPDATE usage_metrics AS metric SET "
            "context_type = 'INTENTION', "
            "declared_category = intention.category, "
            "planned_duration_seconds = CASE "
            "WHEN intention.ends_at IS NULL THEN NULL "
            "ELSE EXTRACT(EPOCH FROM (intention.ends_at - intention.starts_at))::integer END "
            "FROM intentions AS intention WHERE metric.intention_id = intention.id"
        )
    )
    op.alter_column("usage_metrics", "client_metric_id", server_default=None)
    op.alter_column("usage_metrics", "context_type", server_default=None)
    op.alter_column("usage_metrics", "category_taxonomy_version", server_default=None)
    op.alter_column("usage_metrics", "window_duration_seconds", nullable=False)
    op.alter_column("usage_metrics", "payload_fingerprint", nullable=False)
    op.create_foreign_key(
        "fk_usage_metrics_focus_session_id",
        "usage_metrics",
        "focus_sessions",
        ["focus_session_id"],
        ["id"],
        ondelete="SET NULL",
    )
    op.create_index("ix_usage_metrics_focus_session_id", "usage_metrics", ["focus_session_id"])
    op.create_unique_constraint(
        "uq_metric_profile_client", "usage_metrics", ["profile_id", "client_metric_id"]
    )

    op.create_table(
        "intervention_response_events",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("intervention_id", sa.Uuid(), nullable=False),
        sa.Column("action", sa.String(length=30), nullable=False),
        sa.Column("responded_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("postponed_until", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint("action <> 'PENDING'", name="ck_response_action_not_pending"),
        sa.ForeignKeyConstraint(["intervention_id"], ["interventions.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_intervention_response_events_profile_id",
        "intervention_response_events",
        ["profile_id"],
    )
    op.create_index(
        "ix_response_intervention_responded_at",
        "intervention_response_events",
        ["intervention_id", "responded_at"],
    )

    op.execute(
        sa.text(
            "UPDATE consent_events SET consent_type = CASE consent_type "
            "WHEN 'privacy_notice' THEN 'PRIVACY_NOTICE' "
            "WHEN 'usage_metrics_processing' THEN 'USAGE_METRICS_PROCESSING' "
            "WHEN 'model_training' THEN 'MODEL_TRAINING' END"
        )
    )
    op.create_check_constraint(
        "ck_consent_type_controlled",
        "consent_events",
        "consent_type IN ('PRIVACY_NOTICE', 'USAGE_METRICS_PROCESSING', 'MODEL_TRAINING')",
    )


def downgrade() -> None:
    op.drop_constraint("ck_consent_type_controlled", "consent_events", type_="check")
    op.execute(
        sa.text(
            "UPDATE consent_events SET consent_type = CASE consent_type "
            "WHEN 'PRIVACY_NOTICE' THEN 'privacy_notice' "
            "WHEN 'USAGE_METRICS_PROCESSING' THEN 'usage_metrics_processing' "
            "WHEN 'MODEL_TRAINING' THEN 'model_training' END"
        )
    )

    op.drop_index(
        "ix_response_intervention_responded_at", table_name="intervention_response_events"
    )
    op.drop_index(
        "ix_intervention_response_events_profile_id",
        table_name="intervention_response_events",
    )
    op.drop_table("intervention_response_events")

    op.drop_constraint("uq_metric_profile_client", "usage_metrics", type_="unique")
    op.drop_index("ix_usage_metrics_focus_session_id", table_name="usage_metrics")
    op.drop_constraint("fk_usage_metrics_focus_session_id", "usage_metrics", type_="foreignkey")
    op.drop_column("usage_metrics", "payload_fingerprint")
    op.drop_column("usage_metrics", "window_duration_seconds")
    op.drop_column("usage_metrics", "category_taxonomy_version")
    op.drop_column("usage_metrics", "declared_category")
    op.drop_column("usage_metrics", "context_type")
    op.drop_column("usage_metrics", "focus_session_id")
    op.drop_column("usage_metrics", "client_metric_id")
    op.alter_column(
        "usage_metrics",
        "planned_duration_seconds",
        new_column_name="expected_duration_seconds",
    )
    op.alter_column("usage_metrics", "observed_category", new_column_name="activity_category")

    op.alter_column(
        "focus_sessions",
        "category",
        new_column_name="activity",
        existing_type=sa.String(length=50),
        type_=sa.String(length=120),
        existing_nullable=False,
    )
    op.drop_column("focus_sessions", "category_taxonomy_version")

    op.add_column(
        "intentions",
        sa.Column("title", sa.String(length=120), server_default="", nullable=False),
    )
    op.alter_column("intentions", "title", server_default=None)
    op.drop_column("intentions", "category_taxonomy_version")
