"""Personal messages, separate from generated interventions.

Revision ID: 20261102_0013
Revises: 20261102_0012
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261102_0013"
down_revision: str | None = "20261102_0012"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "personal_messages",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("content", sa.String(2000), nullable=False),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.CheckConstraint(
            "length(content) BETWEEN 1 AND 2000", name="ck_personal_message_content"
        ),
    )
    op.create_index(
        "ix_personal_messages_profile_created",
        "personal_messages",
        ["profile_id", "created_at", "id"],
    )


def downgrade() -> None:
    op.drop_table("personal_messages")
