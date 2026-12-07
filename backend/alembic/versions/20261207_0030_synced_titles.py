"""Add optional synchronized titles for goals and habits."""

import sqlalchemy as sa

from alembic import op

revision = "20261207_0030"
down_revision = "20261207_0029"
branch_labels = None
depends_on = None


def upgrade() -> None:
    for table in ("goals", "habits"):
        op.add_column(table, sa.Column("title", sa.String(200), nullable=True))


def downgrade() -> None:
    # A downgrade permanently discards the synchronized titles.
    for table in ("habits", "goals"):
        op.drop_column(table, "title")
