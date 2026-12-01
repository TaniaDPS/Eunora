"""Frozen category policy for revisions 0002/0003; do not follow future taxonomies."""

from collections.abc import Sequence
from dataclasses import dataclass
from typing import cast

import sqlalchemy as sa
from sqlalchemy.engine import Connection
from sqlalchemy.sql.elements import ColumnElement

TAXONOMY_VERSION = "categories-provisional-v1"
CANONICAL_CATEGORIES = (
    "study",
    "work",
    "social",
    "video",
    "entertainment",
    "communication",
    "wellbeing",
    "rest",
    "other",
    "unknown",
)
# The whitespace recognized by str.strip(), frozen for these historical revisions.
WHITESPACE = (
    "\t\n\v\f\r\x1c\x1d\x1e\x1f \x85\xa0\u1680"
    "\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a"
    "\u2028\u2029\u202f\u205f\u3000"
)


@dataclass(frozen=True)
class CategoryColumn:
    table: str
    column: str
    preserve_null: bool = False


LEGACY_COLUMNS = (
    CategoryColumn("intentions", "category"),
    CategoryColumn("focus_sessions", "activity"),
    CategoryColumn("usage_metrics", "activity_category"),
)
CURRENT_COLUMNS = (
    CategoryColumn("intentions", "category"),
    CategoryColumn("focus_sessions", "category"),
    CategoryColumn("usage_metrics", "observed_category"),
    CategoryColumn("usage_metrics", "declared_category", preserve_null=True),
)


def lock_category_tables(connection: Connection) -> None:
    if connection.dialect.name != "postgresql":
        raise RuntimeError("Category migration requires a live PostgreSQL connection")
    connection.execute(
        sa.text("LOCK TABLE intentions, focus_sessions, usage_metrics IN ACCESS EXCLUSIVE MODE")
    )


def normalized_category(
    value: ColumnElement[str], *, preserve_null: bool = False
) -> ColumnElement[str | None]:
    trimmed = sa.func.lower(sa.func.btrim(value, WHITESPACE).collate("C"))
    return cast(
        ColumnElement[str | None],
        sa.case(
            (value.is_(None), None if preserve_null else "unknown"),
            (trimmed == "", "unknown"),
            else_=trimmed,
        ),
    )


def validate_categories(connection: Connection, columns: Sequence[CategoryColumn]) -> None:
    failures = []
    for spec in columns:
        table = sa.table(spec.table, sa.column(spec.column, sa.String()))
        normalized = normalized_category(table.c[spec.column], preserve_null=spec.preserve_null)
        count = int(
            connection.scalar(
                sa.select(sa.func.count())
                .select_from(table)
                .where(normalized.not_in(CANONICAL_CATEGORIES))
            )
            or 0
        )
        if count:
            failures.append(f"{spec.table}.{spec.column}: {count} non-migratable rows")
    if failures:
        raise RuntimeError("Category migration stopped; " + "; ".join(failures))


def validate_taxonomy_versions(connection: Connection) -> None:
    failures = []
    for name in ("intentions", "focus_sessions", "usage_metrics"):
        table = sa.table(name, sa.column("category_taxonomy_version", sa.String()))
        version = table.c.category_taxonomy_version
        count = int(
            connection.scalar(
                sa.select(sa.func.count())
                .select_from(table)
                .where(sa.or_(version.is_(None), version.collate("C") != TAXONOMY_VERSION))
            )
            or 0
        )
        if count:
            failures.append(f"{name}.category_taxonomy_version: {count} unsupported rows")
    if failures:
        raise RuntimeError("Category migration stopped; " + "; ".join(failures))


def guard_intention_titles(connection: Connection) -> None:
    table = sa.table("intentions", sa.column("title", sa.String()))
    count = int(
        connection.scalar(
            sa.select(sa.func.count())
            .select_from(table)
            .where(sa.func.btrim(table.c.title, WHITESPACE).collate("C") != "")
        )
        or 0
    )
    if count:
        raise RuntimeError(
            f"Category migration stopped; intentions.title: {count} non-migratable rows. "
            "An explicit preservation or deletion decision is required."
        )


def normalize_categories(connection: Connection, columns: Sequence[CategoryColumn]) -> None:
    # Call only after ALL category/version/title guards succeeded under the lock.
    for spec in columns:
        table = sa.table(spec.table, sa.column(spec.column, sa.String()))
        value = table.c[spec.column]
        normalized = normalized_category(value, preserve_null=spec.preserve_null)
        connection.execute(
            table.update()
            .where(value.is_distinct_from(normalized))
            .values({spec.column: normalized})
        )
