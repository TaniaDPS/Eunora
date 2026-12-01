"""Record progress transitions without reconstructing legacy history."""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261110_0020"
down_revision: str | None = "20261110_0019"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "progress_events",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column(
            "profile_id",
            sa.Uuid(),
            sa.ForeignKey("anonymous_profiles.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("goal_id", sa.Uuid(), nullable=False),
        sa.Column("task_id", sa.Uuid()),
        sa.Column("is_completed", sa.Boolean(), nullable=False),
        sa.Column("occurred_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["goal_id", "profile_id"], ["goals.id", "goals.profile_id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["task_id", "profile_id"],
            ["goal_tasks.id", "goal_tasks.profile_id"],
            ondelete="CASCADE",
        ),
    )
    op.create_index(
        "ix_progress_profile_occurred", "progress_events", ["profile_id", "occurred_at"]
    )


def downgrade() -> None:
    op.drop_table("progress_events")
