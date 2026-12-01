"""Persist anonymous onboarding preferences without enabling notifications.

Revision ID: 20261107_0015
Revises: 20261102_0014
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261107_0015"
down_revision: str | None = "20261102_0014"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    for name, default in (
        ("suggestions_enabled", sa.true()),
        ("intention_deviation_enabled", sa.true()),
        ("notifications_enabled", sa.false()),
    ):
        op.add_column(
            "intervention_preferences",
            sa.Column(name, sa.Boolean(), nullable=False, server_default=default),
        )
        op.alter_column("intervention_preferences", name, server_default=None)
    op.add_column(
        "intervention_preferences",
        sa.Column("support_style", sa.String(20), nullable=False, server_default="brief"),
    )
    op.alter_column("intervention_preferences", "support_style", server_default=None)
    op.create_check_constraint(
        "ck_preference_support_style",
        "intervention_preferences",
        "support_style IN ('brief', 'reflective', 'practical', 'disabled')",
    )


def downgrade() -> None:
    op.drop_constraint("ck_preference_support_style", "intervention_preferences", type_="check")
    for name in (
        "support_style",
        "notifications_enabled",
        "intention_deviation_enabled",
        "suggestions_enabled",
    ):
        op.drop_column("intervention_preferences", name)
