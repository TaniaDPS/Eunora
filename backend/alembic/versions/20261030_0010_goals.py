"""Personal goals, tasks and optional owner-safe habit relation.

Revision ID: 20261030_0010
Revises: 20261029_0009
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261030_0010"
down_revision: str | None = "20261029_0009"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _label_columns(kind: str) -> list[sa.Column]:
    return [
        sa.Column(
            "label_kind",
            sa.Enum(
                "preset",
                "custom_local",
                name=f"{kind}_label_kind",
                native_enum=False,
                create_constraint=True,
                length=20,
            ),
            nullable=False,
        ),
        sa.Column("label_key", sa.String(64)),
        sa.Column("completed_at", sa.DateTime(timezone=True)),
        sa.Column("archived_at", sa.DateTime(timezone=True)),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
    ]


def _label_check(kind: str) -> sa.CheckConstraint:
    return sa.CheckConstraint(
        "(label_kind = 'preset' AND label_key IS NOT NULL "
        "AND length(label_key) BETWEEN 1 AND 64) OR "
        "(label_kind = 'custom_local' AND label_key IS NULL)",
        name=f"ck_{kind}_label",
    )


def upgrade() -> None:
    op.create_table(
        "goals",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("client_goal_id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("creation_fingerprint", sa.String(64), nullable=False),
        *_label_columns("goal"),
        sa.PrimaryKeyConstraint("id"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.UniqueConstraint("profile_id", "client_goal_id", name="uq_goal_profile_client"),
        sa.UniqueConstraint("id", "profile_id", name="uq_goal_id_profile"),
        _label_check("goal"),
    )
    op.create_index("ix_goals_profile_id", "goals", ["profile_id"])
    op.create_index(
        "ix_goals_profile_state_created",
        "goals",
        ["profile_id", "archived_at", "completed_at", "created_at"],
    )
    op.create_table(
        "goal_tasks",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("client_task_id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("goal_id", sa.Uuid(), nullable=False),
        sa.Column("creation_fingerprint", sa.String(64), nullable=False),
        sa.Column("position", sa.Integer(), nullable=False),
        *_label_columns("task"),
        sa.PrimaryKeyConstraint("id"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(
            ["goal_id", "profile_id"],
            ["goals.id", "goals.profile_id"],
            ondelete="CASCADE",
            name="fk_task_owned_goal",
        ),
        sa.UniqueConstraint("profile_id", "client_task_id", name="uq_task_profile_client"),
        sa.CheckConstraint("position BETWEEN 0 AND 2147483647", name="ck_task_position"),
        _label_check("task"),
    )
    op.create_index(
        "ix_tasks_profile_goal_order",
        "goal_tasks",
        ["profile_id", "goal_id", "archived_at", "position", "created_at", "id"],
    )
    op.add_column("habits", sa.Column("goal_id", sa.Uuid(), nullable=True))
    op.create_index("ix_habits_profile_goal", "habits", ["profile_id", "goal_id"])
    op.create_foreign_key(
        "fk_habit_owned_goal",
        "habits",
        "goals",
        ["goal_id", "profile_id"],
        ["id", "profile_id"],
        ondelete="NO ACTION",
    )


def downgrade() -> None:
    op.drop_constraint("fk_habit_owned_goal", "habits", type_="foreignkey")
    op.drop_index("ix_habits_profile_goal", table_name="habits")
    op.drop_column("habits", "goal_id")
    op.drop_index("ix_tasks_profile_goal_order", table_name="goal_tasks")
    op.drop_table("goal_tasks")
    op.drop_index("ix_goals_profile_state_created", table_name="goals")
    op.drop_index("ix_goals_profile_id", table_name="goals")
    op.drop_table("goals")
