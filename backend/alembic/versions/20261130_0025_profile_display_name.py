"""Persist the visible name on the shared profile."""

import sqlalchemy as sa

from alembic import op

revision = "20261130_0025"
down_revision = "20261130_0024"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("anonymous_profiles", sa.Column("display_name", sa.String(40), nullable=True))


def downgrade() -> None:
    op.drop_column("anonymous_profiles", "display_name")
