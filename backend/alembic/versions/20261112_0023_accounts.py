"""Add email accounts to existing private profiles."""

import sqlalchemy as sa

from alembic import op

revision = "20261112_0023"
down_revision = "20261112_0022"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "accounts",
        sa.Column(
            "profile_id",
            sa.Uuid(),
            sa.ForeignKey("anonymous_profiles.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("email", sa.String(254), nullable=False, unique=True),
        sa.Column("password_hash", sa.String(255), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )


def downgrade() -> None:
    op.drop_table("accounts")
