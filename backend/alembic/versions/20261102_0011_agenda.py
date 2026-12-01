"""Local agenda planning, owner-safe task relations and active-task uniqueness.

Revision ID: 20261102_0011
Revises: 20261030_0010
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261102_0011"
down_revision: str | None = "20261030_0010"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_unique_constraint("uq_task_id_profile", "goal_tasks", ["id", "profile_id"])
    op.create_table(
        "agenda_items",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("client_agenda_item_id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("source_kind", sa.String(20), nullable=False),
        sa.Column("goal_task_id", sa.Uuid()),
        sa.Column("label_kind", sa.String(20)),
        sa.Column("label_key", sa.String(64)),
        sa.Column("scheduled_date", sa.Date(), nullable=False),
        sa.Column("start_time", sa.Time(timezone=False)),
        sa.Column("end_time", sa.Time(timezone=False)),
        sa.Column("time_zone", sa.String(64), nullable=False),
        sa.Column("position", sa.Integer(), nullable=False),
        sa.Column("completed_at", sa.DateTime(timezone=True)),
        sa.Column("archived_at", sa.DateTime(timezone=True)),
        sa.Column("creation_fingerprint", sa.String(64), nullable=False),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(
            ["goal_task_id", "profile_id"],
            ["goal_tasks.id", "goal_tasks.profile_id"],
            name="fk_agenda_owned_task",
            ondelete="CASCADE",
        ),
        sa.UniqueConstraint("profile_id", "client_agenda_item_id", name="uq_agenda_profile_client"),
        sa.CheckConstraint(
            "(source_kind = 'goal_task' AND goal_task_id IS NOT NULL "
            "AND label_kind IS NULL AND label_key IS NULL AND completed_at IS NULL) OR "
            "(source_kind = 'personal_activity' AND goal_task_id IS NULL "
            "AND label_kind IS NOT NULL AND ((label_kind = 'preset' AND label_key IS NOT NULL "
            "AND length(label_key) BETWEEN 1 AND 64) OR "
            "(label_kind = 'custom_local' AND label_key IS NULL)))",
            name="ck_agenda_source",
        ),
        sa.CheckConstraint(
            "(start_time IS NULL AND end_time IS NULL) OR "
            "(start_time IS NOT NULL AND end_time IS NOT NULL AND end_time > start_time)",
            name="ck_agenda_interval",
        ),
        sa.CheckConstraint("position BETWEEN 0 AND 2147483647", name="ck_agenda_position"),
    )
    op.create_index(
        "uq_agenda_active_task",
        "agenda_items",
        ["goal_task_id"],
        unique=True,
        postgresql_where=sa.text("archived_at IS NULL AND goal_task_id IS NOT NULL"),
    )
    op.create_index(
        "ix_agenda_profile_date_time",
        "agenda_items",
        ["profile_id", "scheduled_date", "archived_at", "start_time", "position", "id"],
    )
    op.create_index(
        "ix_agenda_profile_state", "agenda_items", ["profile_id", "archived_at", "completed_at"]
    )


def downgrade() -> None:
    op.drop_table("agenda_items")
    op.drop_constraint("uq_task_id_profile", "goal_tasks", type_="unique")
