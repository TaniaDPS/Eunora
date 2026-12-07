"""Unit checks for policy/SQL orchestration; only PostgreSQL integration tests run Alembic."""

from unittest.mock import Mock

import pytest
import sqlalchemy as sa
from alembic.config import Config
from alembic.script import ScriptDirectory
from sqlalchemy.dialects import postgresql

from app.core.config import Settings
from app.db.legacy_categories import (
    CANONICAL_CATEGORIES,
    CURRENT_COLUMNS,
    LEGACY_COLUMNS,
    TAXONOMY_VERSION,
    WHITESPACE,
    CategoryColumn,
    guard_intention_titles,
    lock_category_tables,
    normalize_categories,
    normalized_category,
    validate_categories,
    validate_taxonomy_versions,
)
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY, ActivityCategory, CategoryTaxonomyVersion

HEAD = "20261207_0030"
CATEGORY_REVISION = "20261003_0003"


@pytest.fixture
def policy_connection():
    # Execute only SQL expressions/guards against small unit tables. btrim is
    # emulated here; this does NOT exercise PostgreSQL DDL, locks or Alembic.
    engine = sa.create_engine("sqlite://")

    @sa.event.listens_for(engine, "connect")
    def register_btrim(dbapi_connection, _):
        dbapi_connection.create_collation("C", lambda left, right: (left > right) - (left < right))
        dbapi_connection.create_function(
            "btrim", 2, lambda value, chars: None if value is None else value.strip(chars)
        )

    metadata = sa.MetaData()
    for name, columns in (
        ("intentions", ["title", "category"]),
        ("focus_sessions", ["activity", "category"]),
        ("usage_metrics", ["activity_category", "observed_category", "declared_category"]),
    ):
        sa.Table(
            name,
            metadata,
            *(sa.Column(column, sa.String()) for column in columns),
            sa.Column("category_taxonomy_version", sa.String()),
        )
    metadata.create_all(engine)
    with engine.begin() as connection:
        yield connection, metadata
    engine.dispose()


@pytest.mark.parametrize("category", CANONICAL_CATEGORIES)
@pytest.mark.parametrize("spelling", ["canonical", "uppercase", "padded", "mixed"])
def test_every_canonical_category_is_normalized_exactly(policy_connection, category, spelling):
    connection, _ = policy_connection
    value = {
        "canonical": category,
        "uppercase": category.upper(),
        "padded": " \t" + category + "\n\xa0",
        "mixed": "\u2003" + category.title() + "\u3000",
    }[spelling]
    assert connection.scalar(sa.select(normalized_category(sa.literal(value)))) == category


@pytest.mark.parametrize("value", [None, "", " \t\r\n", "\xa0\u2003\u3000"])
def test_empty_required_values_become_unknown(policy_connection, value):
    connection, _ = policy_connection
    assert connection.scalar(sa.select(normalized_category(sa.literal(value)))) == "unknown"


def test_optional_declared_category_preserves_absence_but_normalizes_empty(policy_connection):
    connection, _ = policy_connection
    assert (
        connection.scalar(sa.select(normalized_category(sa.literal(None), preserve_null=True)))
        is None
    )
    assert (
        connection.scalar(sa.select(normalized_category(sa.literal(" "), preserve_null=True)))
        == "unknown"
    )


@pytest.mark.parametrize("spec", [*LEGACY_COLUMNS, *CURRENT_COLUMNS])
def test_unknown_categories_stop_without_leaking_values_or_writing(policy_connection, spec):
    connection, metadata = policy_connection
    table = metadata.tables[spec.table]
    secret = "PRIVATE_LEGACY_TEXT"
    connection.execute(table.insert().values({spec.column: secret}))
    connection.execute(table.insert().values({spec.column: "unmapped"}))
    with pytest.raises(RuntimeError) as error:
        validate_categories(connection, [spec])
    assert str(error.value) == (
        f"Category migration stopped; {spec.table}.{spec.column}: 2 non-migratable rows"
    )
    assert secret not in str(error.value)
    assert "unmapped" not in str(error.value)
    assert connection.scalars(sa.select(table.c[spec.column])).all() == [secret, "unmapped"]


@pytest.mark.parametrize("name", ["intentions", "focus_sessions", "usage_metrics"])
@pytest.mark.parametrize(
    "version", ["categories-provisional-v2", " CATEGORIES-PROVISIONAL-V1 ", "", None]
)
def test_unknown_versions_are_rejected_exactly_without_relabeling(policy_connection, name, version):
    connection, metadata = policy_connection
    table = metadata.tables[name]
    connection.execute(table.insert().values(category_taxonomy_version=version))
    with pytest.raises(RuntimeError) as error:
        validate_taxonomy_versions(connection)
    assert str(error.value) == (
        f"Category migration stopped; {name}.category_taxonomy_version: 1 unsupported rows"
    )
    if version:
        assert version not in str(error.value)
    assert connection.scalar(sa.select(table.c.category_taxonomy_version)) == version


def test_validated_categories_normalize_without_changing_versions(policy_connection):
    connection, metadata = policy_connection
    for spec in CURRENT_COLUMNS:
        table = metadata.tables[spec.table]
        connection.execute(
            table.insert().values(
                {spec.column: " STUDY ", "category_taxonomy_version": TAXONOMY_VERSION}
            )
        )
    validate_categories(connection, CURRENT_COLUMNS)
    validate_taxonomy_versions(connection)
    normalize_categories(connection, CURRENT_COLUMNS)
    for spec in CURRENT_COLUMNS:
        table = metadata.tables[spec.table]
        values = connection.scalars(sa.select(table.c[spec.column])).all()
        assert "study" in values
        assert set(values) <= {"study", "unknown", None}
        assert set(connection.scalars(sa.select(table.c.category_taxonomy_version))) == {
            TAXONOMY_VERSION
        }


@pytest.mark.parametrize("title", ["work", "PRIVATE_TITLE_TEXT"])
def test_nonempty_title_requires_decision_even_when_it_names_a_category(policy_connection, title):
    connection, metadata = policy_connection
    table = metadata.tables["intentions"]
    connection.execute(table.insert().values(title=title, category="study"))
    with pytest.raises(RuntimeError) as error:
        guard_intention_titles(connection)
    assert "intentions.title: 1 non-migratable rows" in str(error.value)
    assert title not in str(error.value)
    assert connection.execute(sa.select(table.c.title, table.c.category)).one() == (title, "study")


def test_empty_title_is_not_used_to_infer_a_category(policy_connection):
    connection, metadata = policy_connection
    connection.execute(metadata.tables["intentions"].insert().values(title=" \t", category=""))
    guard_intention_titles(connection)
    spec = CategoryColumn("intentions", "category")
    validate_categories(connection, [spec])
    normalize_categories(connection, [spec])
    assert connection.scalar(sa.select(metadata.tables["intentions"].c.category)) == "unknown"


@pytest.fixture
def migration_spy(monkeypatch):
    def prepare(revision, counts):
        module = ScriptDirectory.from_config(Config("alembic.ini")).get_revision(revision).module
        connection = Mock()
        connection.dialect = postgresql.dialect()
        steps = []
        pending_counts = iter(counts)

        def scalar(statement):
            compiled = statement.compile(dialect=postgresql.dialect())
            assert "count(" in str(compiled)
            steps.append("validation")
            return next(pending_counts)

        def execute(statement):
            sql = str(statement.compile(dialect=postgresql.dialect()))
            steps.append("lock" if sql.startswith("LOCK TABLE") else "write")

        connection.scalar.side_effect = scalar
        connection.execute.side_effect = execute
        operations = Mock()
        operations.get_bind.return_value = connection
        operations.get_context.return_value.as_sql = False
        for name in (
            "add_column",
            "drop_column",
            "alter_column",
            "execute",
            "create_foreign_key",
            "create_index",
            "create_unique_constraint",
            "create_table",
            "create_check_constraint",
        ):
            getattr(operations, name).side_effect = lambda *args, **kwargs: steps.append(
                "ddl/write"
            )
        monkeypatch.setattr(module, "op", operations)
        return module, operations, connection, steps

    return prepare


@pytest.mark.parametrize(
    ("revision", "count"),
    [("20260829_0002", 5), (CATEGORY_REVISION, 7)],
)
def test_all_guards_precede_normalization_and_any_schema_changes(migration_spy, revision, count):
    module, operations, _, steps = migration_spy(revision, [0] * count)
    module.upgrade()
    assert steps[: count + 1] == ["lock", *("validation" for _ in range(count))]
    assert steps[count + 1] == "write"
    assert "validation" not in steps[count + 1 :]
    if revision == "20260829_0002":
        operations.drop_column.assert_any_call("intentions", "title")
        assert all(
            call.args != ("focus_sessions", "activity")
            for call in operations.drop_column.call_args_list
        )
        rename = next(
            call
            for call in operations.alter_column.call_args_list
            if call.args == ("focus_sessions", "activity")
        )
        assert rename.kwargs["new_column_name"] == "category"


@pytest.mark.parametrize(
    ("revision", "counts", "field"),
    [
        ("20260829_0002", [1], "intentions.title"),
        ("20260829_0002", [0, 0, 0, 2, 0], "focus_sessions.activity"),
        ("20260829_0002", [0, 0, 0, 0, 1], "usage_metrics.activity_category"),
        (CATEGORY_REVISION, [0, 0, 1, 0], "usage_metrics.observed_category"),
        (
            CATEGORY_REVISION,
            [0, 0, 0, 0, 0, 1, 0],
            "focus_sessions.category_taxonomy_version",
        ),
    ],
)
def test_failed_preflight_never_updates_drops_or_renames(migration_spy, revision, counts, field):
    module, operations, _, steps = migration_spy(revision, counts)
    with pytest.raises(RuntimeError, match=field):
        module.upgrade()
    assert steps == ["lock", *("validation" for _ in counts)]
    for name in ("drop_column", "alter_column", "add_column", "execute", "create_table"):
        getattr(operations, name).assert_not_called()


@pytest.mark.parametrize(
    "revision",
    ["20260829_0002", CATEGORY_REVISION],
)
def test_offline_generation_is_rejected_before_mutations(migration_spy, revision):
    module, operations, connection, steps = migration_spy(revision, [])
    operations.get_context.return_value.as_sql = True
    with pytest.raises(RuntimeError, match="offline SQL is unsafe"):
        module.upgrade()
    assert not steps
    connection.execute.assert_not_called()


def test_0002_downgrade_renames_category_back_to_activity_without_fabricating_values(migration_spy):
    module, operations, _, _ = migration_spy("20260829_0002", [])
    module.downgrade()
    rename = next(
        call
        for call in operations.alter_column.call_args_list
        if call.args == ("focus_sessions", "category")
    )
    assert rename.kwargs["new_column_name"] == "activity"
    assert rename.kwargs["type_"].length == 120
    assert all(
        call.args != ("focus_sessions", "category")
        for call in operations.drop_column.call_args_list
    )
    assert not any(
        call.args[0] == "focus_sessions" for call in operations.add_column.call_args_list
    )


def test_0003_downgrade_keeps_normalized_values_and_schema(migration_spy):
    module, operations, connection, steps = migration_spy(
        CATEGORY_REVISION,
        [],
    )

    module.downgrade()

    assert not steps
    connection.execute.assert_not_called()
    operations.alter_column.assert_not_called()
    operations.drop_column.assert_not_called()


def test_only_the_existing_provisional_taxonomy_is_supported():
    assert CANONICAL_CATEGORIES == tuple(category.value for category in ActivityCategory)
    assert TAXONOMY_VERSION == CURRENT_CATEGORY_TAXONOMY.value
    assert list(CategoryTaxonomyVersion) == [CategoryTaxonomyVersion.PROVISIONAL_V1]
    assert WHITESPACE.strip() == ""


def test_configured_revision_matches_the_single_alembic_head(monkeypatch):
    monkeypatch.delenv("EXPECTED_DB_REVISION", raising=False)
    assert Settings(_env_file=None).expected_db_revision == HEAD
    assert ScriptDirectory.from_config(Config("alembic.ini")).get_heads() == [HEAD]


def test_non_postgresql_locks_are_rejected():
    connection = Mock()
    connection.dialect.name = "sqlite"
    with pytest.raises(RuntimeError, match="live PostgreSQL"):
        lock_category_tables(connection)
    connection.execute.assert_not_called()


@pytest.mark.parametrize("database_name", ["bienestar", "bienestar_testing", "test_bienestar", ""])
def test_migration_fixture_rejects_unsafe_database_names_before_connecting(
    monkeypatch, database_name
):
    from tests.integration import test_legacy_category_migration as integration

    monkeypatch.setattr(
        integration, "_integration_url", lambda: f"postgresql+psycopg://localhost/{database_name}"
    )
    engine_factory = Mock()
    monkeypatch.setattr(integration.sa, "create_engine", engine_factory)
    fixture = integration.migration_database.__wrapped__()
    with pytest.raises(RuntimeError, match="database ending in '_test'"):
        next(fixture)
    engine_factory.assert_not_called()
