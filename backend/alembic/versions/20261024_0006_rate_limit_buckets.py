"""Add shared PostgreSQL rate-limit counters.

Revision ID: 20261024_0006
Revises: 20261024_0005
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261024_0006"
down_revision: str | None = "20261024_0005"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "rate_limit_buckets",
        sa.Column("scope", sa.String(length=40), nullable=False),
        sa.Column("subject_digest", sa.String(length=64), nullable=False),
        sa.Column("window_start", sa.BigInteger(), nullable=False),
        sa.Column("requests", sa.Integer(), nullable=False),
        sa.CheckConstraint(
            "requests >= 1",
            name="ck_rate_limit_requests_positive",
        ),
        sa.PrimaryKeyConstraint("scope", "subject_digest"),
    )
    op.create_index(
        "ix_rate_limit_buckets_window_start",
        "rate_limit_buckets",
        ["window_start"],
    )


def downgrade() -> None:
    op.drop_index(
        "ix_rate_limit_buckets_window_start",
        table_name="rate_limit_buckets",
    )
    op.drop_table("rate_limit_buckets")
