"""Keep partial capture distinct from complete and legacy observations.

Revision ID: 20261108_0017
Revises: 20261107_0016
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261108_0017"
down_revision: str | None = "20261107_0016"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # NULL means not reported by an older client; never backfill a claim of coverage.
    op.add_column("usage_metrics", sa.Column("coverage_complete", sa.Boolean(), nullable=True))


def downgrade() -> None:
    op.drop_column("usage_metrics", "coverage_complete")
