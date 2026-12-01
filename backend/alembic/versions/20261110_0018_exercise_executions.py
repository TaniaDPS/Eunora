"""Persist voluntary pause executions independently of intervention acceptance."""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261110_0018"
down_revision: str | None = "20261108_0017"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "exercise_executions",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column(
            "profile_id",
            sa.Uuid(),
            sa.ForeignKey("anonymous_profiles.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("exercise_id", sa.String(30), nullable=False),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("status", sa.String(15), nullable=False),
        sa.Column(
            "intervention_id", sa.Uuid(), sa.ForeignKey("interventions.id", ondelete="SET NULL")
        ),
        sa.Column(
            "focus_session_id", sa.Uuid(), sa.ForeignKey("focus_sessions.id", ondelete="SET NULL")
        ),
        sa.Column("client_finish_id", sa.Uuid()),
        sa.Column("ended_at", sa.DateTime(timezone=True)),
        sa.Column("effective_seconds", sa.Integer()),
        sa.Column("result", sa.JSON(none_as_null=True)),
        sa.CheckConstraint(
            "status IN ('active', 'completed', 'abandoned')", name="ck_execution_status"
        ),
        sa.CheckConstraint(
            "(status = 'active' AND ended_at IS NULL AND client_finish_id IS NULL "
            "AND effective_seconds IS NULL AND result IS NULL) OR "
            "(status <> 'active' AND ended_at IS NOT NULL AND ended_at >= started_at "
            "AND client_finish_id IS NOT NULL "
            "AND ((status = 'abandoned' AND effective_seconds IS NULL) OR "
            "(effective_seconds IS NOT NULL AND effective_seconds BETWEEN 0 AND 86400)))",
            name="ck_execution_finish",
        ),
    )
    op.create_index(
        "ix_executions_profile_started", "exercise_executions", ["profile_id", "started_at", "id"]
    )


def downgrade() -> None:
    op.drop_table("exercise_executions")
