"""Extend registered-account content in goals, tasks, habits and Agenda."""

import sqlalchemy as sa

from alembic import op

revision = "20261207_0031"
down_revision = "20261207_0030"
branch_labels = None
depends_on = None


def upgrade() -> None:
    for table in ("goals", "habits", "agenda_items"):
        op.add_column(table, sa.Column("category", sa.String(16), nullable=True))
        op.add_column(table, sa.Column("cleared_content_mask", sa.SmallInteger(), nullable=True))
    op.add_column("goals", sa.Column("timeframe_mode", sa.String(16), nullable=True))
    op.add_column("goals", sa.Column("timeframe_date", sa.Date(), nullable=True))
    op.add_column("goal_tasks", sa.Column("title", sa.String(200), nullable=True))
    op.add_column("agenda_items", sa.Column("title", sa.String(200), nullable=True))
    op.add_column("agenda_items", sa.Column("goal_id", sa.Uuid(), nullable=True))
    op.add_column(
        "agenda_items", sa.Column("estimated_duration_minutes", sa.SmallInteger(), nullable=True)
    )

    op.create_check_constraint(
        "ck_goal_timeframe",
        "goals",
        "(timeframe_mode IS NULL AND timeframe_date IS NULL) OR "
        "(timeframe_mode IS NOT NULL AND ((timeframe_mode = 'date' AND "
        "timeframe_date IS NOT NULL) OR (timeframe_mode IN "
        "('thisWeek', 'thisMonth', 'noDate', 'continuous') AND timeframe_date IS NULL)))",
    )
    op.create_check_constraint(
        "ck_agenda_personal_content",
        "agenda_items",
        "source_kind = 'personal_activity' OR "
        "(title IS NULL AND category IS NULL AND goal_id IS NULL)",
    )
    op.create_check_constraint(
        "ck_agenda_duration_estimate",
        "agenda_items",
        "estimated_duration_minutes BETWEEN 1 AND 1439",
    )
    op.create_foreign_key(
        "fk_agenda_owned_goal",
        "agenda_items",
        "goals",
        ["goal_id", "profile_id"],
        ["id", "profile_id"],
        ondelete="NO ACTION",
    )


def downgrade() -> None:
    # New values and explicit-clear markers are discarded; BE-5 titles remain.
    op.drop_constraint("fk_agenda_owned_goal", "agenda_items", type_="foreignkey")
    op.drop_constraint("ck_agenda_duration_estimate", "agenda_items", type_="check")
    op.drop_constraint("ck_agenda_personal_content", "agenda_items", type_="check")
    op.drop_constraint("ck_goal_timeframe", "goals", type_="check")
    op.drop_column("agenda_items", "estimated_duration_minutes")
    op.drop_column("agenda_items", "goal_id")
    op.drop_column("agenda_items", "title")
    op.drop_column("goal_tasks", "title")
    op.drop_column("goals", "timeframe_date")
    op.drop_column("goals", "timeframe_mode")
    for table in ("agenda_items", "habits", "goals"):
        op.drop_column(table, "cleared_content_mask")
        op.drop_column(table, "category")
