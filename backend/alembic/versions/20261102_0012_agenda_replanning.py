"""Durable idempotency receipts for explicitly confirmed agenda plans.

Revision ID: 20261102_0012
Revises: 20261102_0011
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261102_0012"
down_revision: str | None = "20261102_0011"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "agenda_replan_applications",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("client_application_id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("creation_fingerprint", sa.String(64), nullable=False),
        sa.Column("changes", sa.JSON(), nullable=False),
        sa.Column(
            "applied_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.UniqueConstraint("profile_id", "client_application_id", name="uq_replan_profile_client"),
    )
    op.create_index(
        "ix_replan_profile_applied", "agenda_replan_applications", ["profile_id", "applied_at"]
    )


def downgrade() -> None:
    op.drop_table("agenda_replan_applications")
