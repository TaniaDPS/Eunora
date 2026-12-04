"""Add email verification and password reset without altering existing credentials."""

import sqlalchemy as sa

from alembic import op

revision = "20261203_0026"
down_revision = "20261130_0025"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("accounts", sa.Column("email_verified_at", sa.DateTime(timezone=True)))
    op.create_table(
        "account_verification_codes",
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("purpose", sa.String(20), nullable=False),
        sa.Column("email_digest", sa.String(64), nullable=False),
        sa.Column("code_digest", sa.String(64), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("confirmed_at", sa.DateTime(timezone=True)),
        sa.Column("failed_attempts", sa.Integer(), nullable=False),
        sa.PrimaryKeyConstraint("profile_id", "purpose"),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.CheckConstraint(
            "purpose IN ('verify_email', 'reset_password')", name="ck_account_code_purpose"
        ),
        sa.CheckConstraint("failed_attempts >= 0", name="ck_account_code_attempts"),
    )


def downgrade() -> None:
    op.drop_table("account_verification_codes")
    op.drop_column("accounts", "email_verified_at")
