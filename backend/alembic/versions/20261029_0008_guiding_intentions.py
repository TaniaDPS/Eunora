"""Separate personal guiding intentions from technical detector intentions.

Revision ID: 20261029_0008
Revises: 20261025_0007
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261029_0008"
down_revision: str | None = "20261025_0007"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "guiding_intentions",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("client_guiding_intention_id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column(
            "area",
            sa.Enum(
                "social_media",
                "focus_study",
                "rest",
                "organization_goals",
                "emotional_wellbeing",
                "other",
                name="guiding_area",
                native_enum=False,
                create_constraint=True,
                length=30,
            ),
            nullable=False,
        ),
        sa.Column(
            "statement_kind",
            sa.Enum(
                "preset",
                "custom_local",
                name="guiding_statement_kind",
                native_enum=False,
                create_constraint=True,
                length=20,
            ),
            nullable=False,
        ),
        sa.Column("statement_key", sa.String(64)),
        sa.Column(
            "suggestion_frequency",
            sa.Enum(
                "frequent",
                "balanced",
                "calm",
                name="guiding_suggestion_frequency",
                native_enum=False,
                create_constraint=True,
                length=20,
            ),
            nullable=False,
        ),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ended_at", sa.DateTime(timezone=True)),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.UniqueConstraint(
            "profile_id", "client_guiding_intention_id", name="uq_guiding_profile_client"
        ),
        sa.CheckConstraint(
            "ended_at IS NULL OR ended_at > started_at", name="ck_guiding_valid_interval"
        ),
        sa.CheckConstraint(
            "(statement_kind = 'preset' AND statement_key IS NOT NULL) OR "
            "(statement_kind = 'custom_local' AND statement_key IS NULL)",
            name="ck_guiding_statement_kind_key",
        ),
        sa.CheckConstraint(
            "statement_key IS NULL OR length(statement_key) BETWEEN 1 AND 64",
            name="ck_guiding_statement_key_length",
        ),
    )
    op.create_index("ix_guiding_intentions_profile_id", "guiding_intentions", ["profile_id"])
    op.create_index(
        "ix_guiding_profile_started_at", "guiding_intentions", ["profile_id", "started_at"]
    )
    op.create_index(
        "uq_guiding_profile_current",
        "guiding_intentions",
        ["profile_id"],
        unique=True,
        postgresql_where=sa.text("ended_at IS NULL"),
    )
    op.add_column("usage_metrics", sa.Column("guiding_intention_id", sa.Uuid(), nullable=True))
    op.create_index(
        "ix_usage_metrics_guiding_intention_id", "usage_metrics", ["guiding_intention_id"]
    )
    op.create_foreign_key(
        "fk_usage_metrics_guiding_intention_id",
        "usage_metrics",
        "guiding_intentions",
        ["guiding_intention_id"],
        ["id"],
        ondelete="SET NULL",
    )


def downgrade() -> None:
    op.drop_constraint("fk_usage_metrics_guiding_intention_id", "usage_metrics", type_="foreignkey")
    op.drop_index("ix_usage_metrics_guiding_intention_id", table_name="usage_metrics")
    op.drop_column("usage_metrics", "guiding_intention_id")
    op.drop_index("uq_guiding_profile_current", table_name="guiding_intentions")
    op.drop_index("ix_guiding_profile_started_at", table_name="guiding_intentions")
    op.drop_index("ix_guiding_intentions_profile_id", table_name="guiding_intentions")
    op.drop_table("guiding_intentions")
