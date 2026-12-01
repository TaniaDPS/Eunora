"""Validate and normalize existing provisional categories without relabeling versions.

Revision ID: 20261003_0003
Revises: 20260829_0002
Create Date: 2026-10-03
"""

from collections.abc import Sequence

from alembic import op
from app.db.legacy_categories import (
    CURRENT_COLUMNS,
    lock_category_tables,
    normalize_categories,
    validate_categories,
    validate_taxonomy_versions,
)

revision: str = "20261003_0003"
down_revision: str | None = "20260829_0002"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    if op.get_context().as_sql:
        raise RuntimeError(
            "Category migration requires live PostgreSQL validation; offline SQL is unsafe"
        )
    connection = op.get_bind()
    lock_category_tables(connection)
    validate_categories(connection, CURRENT_COLUMNS)
    validate_taxonomy_versions(connection)
    normalize_categories(connection, CURRENT_COLUMNS)


def downgrade() -> None:
    # 0003 only validates/normalizes data; the schema is already the 0002 schema.
    # Preserve canonical values instead of inventing their previous spelling.
    pass
