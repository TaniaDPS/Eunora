"""Add private habit configuration and owner-safe daily completions.

Revision ID: 20261029_0009
Revises: 20261029_0008
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261029_0009"
down_revision: str | None = "20261029_0008"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "habits",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("client_habit_id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("creation_fingerprint", sa.String(64), nullable=False),
        sa.Column(
            "label_kind",
            sa.Enum(
                "preset",
                "custom_local",
                name="habit_label_kind",
                native_enum=False,
                create_constraint=True,
                length=20,
            ),
            nullable=False,
        ),
        sa.Column("label_key", sa.String(64)),
        sa.Column(
            "frequency_type",
            sa.Enum(
                "daily",
                "specific_days",
                "times_per_week",
                name="habit_frequency_type",
                native_enum=False,
                create_constraint=True,
                length=20,
            ),
            nullable=False,
        ),
        sa.Column("weekdays_mask", sa.Integer(), nullable=False),
        sa.Column("times_per_week", sa.Integer()),
        sa.Column("scheduled_time", sa.Time(timezone=False)),
        sa.Column("time_zone", sa.String(64), nullable=False),
        sa.Column("is_active", sa.Boolean(), nullable=False),
        sa.Column("archived_at", sa.DateTime(timezone=True)),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.UniqueConstraint("profile_id", "client_habit_id", name="uq_habit_profile_client"),
        sa.UniqueConstraint("id", "profile_id", name="uq_habit_id_profile"),
        sa.CheckConstraint(
            "(label_kind = 'preset' AND label_key IS NOT NULL "
            "AND length(label_key) BETWEEN 1 AND 64) "
            "OR (label_kind = 'custom_local' AND label_key IS NULL)",
            name="ck_habit_label",
        ),
        sa.CheckConstraint(
            "(frequency_type = 'daily' AND weekdays_mask = 0 AND times_per_week IS NULL) OR "
            "(frequency_type = 'specific_days' AND weekdays_mask BETWEEN 1 AND 127 "
            "AND times_per_week IS NULL) OR (frequency_type = 'times_per_week' "
            "AND weekdays_mask = 0 AND times_per_week BETWEEN 1 AND 7 "
            "AND times_per_week IS NOT NULL)",
            name="ck_habit_frequency",
        ),
        sa.CheckConstraint(
            "archived_at IS NULL OR NOT is_active", name="ck_habit_archived_inactive"
        ),
    )
    op.create_index("ix_habits_profile_id", "habits", ["profile_id"])
    op.create_index(
        "ix_habits_profile_state_created",
        "habits",
        ["profile_id", "archived_at", "is_active", "created_at"],
    )
    op.create_table(
        "habit_completions",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("client_completion_id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("habit_id", sa.Uuid(), nullable=False),
        sa.Column("completed_on", sa.Date(), nullable=False),
        sa.Column("recorded_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(
            ["habit_id", "profile_id"],
            ["habits.id", "habits.profile_id"],
            ondelete="CASCADE",
            name="fk_completion_owned_habit",
        ),
        sa.UniqueConstraint("habit_id", "completed_on", name="uq_completion_habit_date"),
        sa.UniqueConstraint(
            "profile_id", "client_completion_id", name="uq_completion_profile_client"
        ),
    )
    op.create_index(
        "ix_completions_profile_date", "habit_completions", ["profile_id", "completed_on"]
    )
    op.create_index("ix_completions_habit_date", "habit_completions", ["habit_id", "completed_on"])


def downgrade() -> None:
    op.drop_index("ix_completions_habit_date", table_name="habit_completions")
    op.drop_index("ix_completions_profile_date", table_name="habit_completions")
    op.drop_table("habit_completions")
    op.drop_index("ix_habits_profile_state_created", table_name="habits")
    op.drop_index("ix_habits_profile_id", table_name="habits")
    op.drop_table("habits")
