"""Add Google accounts without changing existing email credentials."""

import sqlalchemy as sa

from alembic import op

revision = "20261130_0024"
down_revision = "20261112_0023"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("accounts", sa.Column("google_sub", sa.String(255), nullable=True))
    op.alter_column("accounts", "password_hash", existing_type=sa.String(255), nullable=True)
    op.create_unique_constraint("uq_accounts_google_sub", "accounts", ["google_sub"])
    op.create_check_constraint(
        "ck_accounts_credentials", "accounts", "password_hash IS NOT NULL OR google_sub IS NOT NULL"
    )


def downgrade() -> None:
    # A downgrade must not silently delete Google-only accounts or their profiles.
    google_accounts = op.get_bind().execute(
        sa.text("SELECT 1 FROM accounts WHERE google_sub IS NOT NULL LIMIT 1")
    )
    if google_accounts.first():
        raise RuntimeError("Cannot downgrade while Google accounts exist.")
    op.drop_constraint("ck_accounts_credentials", "accounts", type_="check")
    op.drop_constraint("uq_accounts_google_sub", "accounts", type_="unique")
    op.alter_column("accounts", "password_hash", existing_type=sa.String(255), nullable=False)
    op.drop_column("accounts", "google_sub")
