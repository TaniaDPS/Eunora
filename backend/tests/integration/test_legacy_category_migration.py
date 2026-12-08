"""Real PostgreSQL/Alembic migration tests in isolated schemas of a *_test database."""

import asyncio
import io
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
import sqlalchemy as sa
from alembic.config import Config
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from alembic import command
from app.core.config import settings
from app.db.legacy_categories import CANONICAL_CATEGORIES, TAXONOMY_VERSION
from app.db.session import get_db
from app.main import app
from tests.integration.conftest import _integration_url

pytestmark = pytest.mark.integration
HEAD = "20261207_0031"
CATEGORY_REVISION = "20261003_0003"
LEGACY = "20260829_0001"
CURRENT = "20260829_0002"
TABLES = ("anonymous_profiles", "intentions", "focus_sessions", "usage_metrics")
LEGACY_SNAPSHOT_STATE = {
    "coverage_complete": None,
    "guiding_intention_id": None,
    "feature_version": None,
    "feature_snapshot": None,
    "feature_exclusion_reason": None,
}
LEGACY_FOCUS_STATE = {
    "goal_task_id": None,
    "agenda_item_id": None,
    "timing_version": None,
}
INSTANT = datetime(2026, 10, 3, 12, tzinfo=UTC)


@pytest.fixture
def migration_database():
    # Check the database suffix before creating a schema or making a connection.
    url = make_url(_integration_url())
    if not (url.database or "").endswith("_test"):
        raise RuntimeError("Migration tests require a database ending in '_test'")
    schema = "migration_" + uuid4().hex
    admin = sa.create_engine(url, poolclass=NullPool, connect_args={"connect_timeout": 3})
    scoped_engine = None
    schema_created = False
    try:
        with admin.begin() as connection:
            connection.execute(sa.schema.CreateSchema(schema))
        schema_created = True
        scoped_url = url.update_query_dict({"options": f"-csearch_path={schema}"})
        scoped_engine = sa.create_engine(
            scoped_url, poolclass=NullPool, connect_args={"connect_timeout": 3}
        )
        config = Config("alembic.ini", stdout=io.StringIO())
        config.attributes["configure_logging"] = False
        config.set_main_option(
            "sqlalchemy.url", scoped_url.render_as_string(hide_password=False).replace("%", "%%")
        )
        yield SimpleNamespace(engine=scoped_engine, url=scoped_url, config=config)
    finally:
        if scoped_engine is not None:
            scoped_engine.dispose()
        try:
            # Only this random schema in the checked test database is removed.
            if schema_created:
                with admin.begin() as connection:
                    connection.execute(sa.schema.DropSchema(schema, cascade=True, if_exists=True))
        finally:
            admin.dispose()


def reflect(engine, name):
    return sa.Table(name, sa.MetaData(), autoload_with=engine)


def test_capture_coverage_migration_preserves_legacy_rows_and_roundtrips(migration_database):
    database = migration_database
    command.upgrade(database.config, LEGACY)
    seed_legacy(database, ["study", "work"])
    command.upgrade(database.config, "20261107_0016")
    before = snapshot(database)
    command.upgrade(database.config, "head")
    table = reflect(database.engine, "usage_metrics")
    with database.engine.begin() as connection:
        rows = connection.execute(sa.select(table)).mappings().all()
        assert len(rows) == 2
        assert all(row["coverage_complete"] is None for row in rows)
        for index, row in enumerate(rows):
            connection.execute(
                table.update().where(table.c.id == row["id"]).values(coverage_complete=index == 0)
            )
    command.downgrade(database.config, "20261107_0016")
    assert snapshot(database) == before
    command.upgrade(database.config, "head")
    with database.engine.connect() as connection:
        assert all(
            value is None for value in connection.scalars(sa.select(table.c.coverage_complete))
        )


def current_revision(database):
    with database.engine.connect() as connection:
        return connection.scalar(sa.text("SELECT version_num FROM alembic_version"))


def snapshot(database):
    result = {}
    with database.engine.connect() as connection:
        for name in TABLES:
            table = reflect(database.engine, name)
            result[name] = [
                dict(row)
                for row in connection.execute(sa.select(table).order_by(table.c.id)).mappings()
            ]

            # P-09: excluir el nuevo identificador de las comparaciones
            # entre revisiones históricas de la base de datos.
            if name == "focus_sessions":
                for row in result[name]:
                    row.pop("client_focus_id", None)

    return result


def seed_legacy(database, values, *, title=""):
    tables = {name: reflect(database.engine, name) for name in TABLES}
    profiles = [uuid4(), uuid4()]
    expected = []
    with database.engine.begin() as connection:
        connection.execute(
            tables["anonymous_profiles"].insert(),
            [{"id": profile_id, "improvement_areas": []} for profile_id in profiles],
        )
        for index, value in enumerate(values):
            profile_id = profiles[index % 2]
            intention_id, focus_id, metric_id = uuid4(), uuid4(), uuid4()
            connection.execute(
                tables["intentions"]
                .insert()
                .values(
                    id=intention_id,
                    profile_id=profile_id,
                    title=title,
                    category=value,
                    starts_at=INSTANT,
                    ends_at=INSTANT + timedelta(minutes=30),
                    status="PLANNED",
                )
            )
            connection.execute(
                tables["focus_sessions"]
                .insert()
                .values(
                    id=focus_id,
                    profile_id=profile_id,
                    intention_id=intention_id,
                    activity=value,
                    planned_duration_seconds=1800,
                    started_at=INSTANT,
                    outcome="COMPLETED",
                    ended_at=INSTANT + timedelta(minutes=30),
                )
            )
            connection.execute(
                tables["usage_metrics"]
                .insert()
                .values(
                    id=metric_id,
                    profile_id=profile_id,
                    intention_id=intention_id,
                    activity_category=value,
                    window_start=INSTANT,
                    window_end=INSTANT + timedelta(minutes=5),
                    observed_duration_seconds=60,
                    expected_duration_seconds=1800,
                    opening_count=1,
                    strategy_name="rules",
                    strategy_version="rules-v1.1",
                    divergence_detected=False,
                    detection_score=0.0,
                    detection_reason="legacy_test",
                    created_at=INSTANT,
                )
            )
            expected.append(
                {
                    "profile": profile_id,
                    "intention": intention_id,
                    "focus": focus_id,
                    "metric": metric_id,
                    "category": value.strip().lower() or "unknown",
                }
            )
    return expected


def assert_migrated(database, expected, before):
    after = snapshot(database)
    for name in TABLES:
        assert len(after[name]) == len(before[name])
        assert {row["id"] for row in after[name]} == {row["id"] for row in before[name]}
    indexed = {name: {row["id"]: row for row in rows} for name, rows in after.items()}
    for item in expected:
        intention = indexed["intentions"][item["intention"]]
        focus = indexed["focus_sessions"][item["focus"]]
        metric = indexed["usage_metrics"][item["metric"]]
        for row in (intention, focus, metric):
            assert row["profile_id"] == item["profile"]
            assert row["category_taxonomy_version"] == TAXONOMY_VERSION
        assert (
            intention["category"]
            == focus["category"]
            == metric["observed_category"]
            == (item["category"])
        )
        assert metric["declared_category"] == item["category"]
        assert focus["intention_id"] == metric["intention_id"] == item["intention"]
        assert metric["context_type"] == "INTENTION"
    assert current_revision(database) == HEAD


@pytest.mark.parametrize(
    "values",
    [
        CANONICAL_CATEGORIES,
        tuple(" \t" + value.upper() + "\n\xa0" for value in CANONICAL_CATEGORIES),
        ("", " \t\r\n", "\u2003\u3000"),
    ],
    ids=["all-canonical", "uppercase-and-whitespace", "empty-to-unknown"],
)
def test_upgrade_from_0001_preserves_categories_owners_relations_and_rows(
    migration_database, values
):
    database = migration_database
    command.upgrade(database.config, LEGACY)
    expected = seed_legacy(database, values)
    before = snapshot(database)
    command.upgrade(database.config, "head")
    assert_migrated(database, expected, before)
    assert "title" not in {
        column["name"] for column in sa.inspect(database.engine).get_columns("intentions")
    }
    assert "activity" not in {
        column["name"] for column in sa.inspect(database.engine).get_columns("focus_sessions")
    }


@pytest.mark.parametrize(
    ("name", "column"),
    [
        ("intentions", "category"),
        ("focus_sessions", "activity"),
        ("usage_metrics", "activity_category"),
    ],
)
def test_unknown_legacy_category_aborts_without_changing_original_data_or_columns(
    migration_database, name, column, caplog
):
    database = migration_database
    command.upgrade(database.config, LEGACY)
    seed_legacy(database, [" WORK "])
    table = reflect(database.engine, name)
    secret = "PRIVATE_LEGACY_TEXT"
    with database.engine.begin() as connection:
        connection.execute(table.update().values({column: secret}))
    before = snapshot(database)
    with pytest.raises(RuntimeError) as error:
        command.upgrade(database.config, "head")
    assert f"{name}.{column}: 1 non-migratable rows" in str(error.value)
    assert secret not in str(error.value)
    assert secret not in caplog.text
    assert current_revision(database) == LEGACY
    assert snapshot(database) == before
    inspector = sa.inspect(database.engine)
    assert "title" in {item["name"] for item in inspector.get_columns("intentions")}
    assert "activity" in {item["name"] for item in inspector.get_columns("focus_sessions")}
    assert "activity_category" in {item["name"] for item in inspector.get_columns("usage_metrics")}
    assert "category_taxonomy_version" not in {
        item["name"] for item in inspector.get_columns("intentions")
    }


@pytest.mark.parametrize("title", ["work", "PRIVATE_TITLE_TEXT"])
def test_title_is_preserved_and_never_used_to_infer_categories(migration_database, title, caplog):
    database = migration_database
    command.upgrade(database.config, LEGACY)
    seed_legacy(database, ["study"], title=title)
    before = snapshot(database)
    with pytest.raises(RuntimeError) as error:
        command.upgrade(database.config, "head")
    assert "intentions.title: 1 non-migratable rows" in str(error.value)
    assert title not in str(error.value)
    if title == "PRIVATE_TITLE_TEXT":
        assert title not in caplog.text
    assert snapshot(database) == before
    assert current_revision(database) == LEGACY


def test_existing_0002_normalizes_current_columns_without_losing_relations(migration_database):
    database = migration_database
    command.upgrade(database.config, LEGACY)
    expected = seed_legacy(database, ["work", "study"])
    command.upgrade(database.config, CURRENT)
    with database.engine.begin() as connection:
        for name, column in (
            ("intentions", "category"),
            ("focus_sessions", "category"),
            ("usage_metrics", "observed_category"),
            ("usage_metrics", "declared_category"),
        ):
            table = reflect(database.engine, name)
            connection.execute(table.update().values({column: " \tVIDEO\n "}))
        metrics = reflect(database.engine, "usage_metrics")
        connection.execute(
            metrics.update()
            .where(metrics.c.id == expected[0]["metric"])
            .values(
                focus_session_id=expected[0]["focus"],
                context_type="FOCUS_SESSION",
            )
        )
        connection.execute(
            metrics.update()
            .where(metrics.c.id == expected[1]["metric"])
            .values(
                intention_id=None,
                declared_category=None,
                context_type="NONE",
            )
        )
    before = snapshot(database)
    command.upgrade(database.config, "head")
    after = snapshot(database)
    for name in TABLES:
        assert len(after[name]) == len(before[name])
        for old, new in zip(before[name], after[name], strict=True):
            category_columns = {"category", "observed_category", "declared_category"}
            expected = {**old, **(LEGACY_SNAPSHOT_STATE if name == "usage_metrics" else {})}
            if name == "focus_sessions":
                expected = {**expected, **LEGACY_FOCUS_STATE}
            elif name == "anonymous_profiles":
                expected = {**expected, "display_name": None}
            assert {
                key: value for key, value in expected.items() if key not in category_columns
            } == {key: value for key, value in new.items() if key not in category_columns}
            for column in category_columns & new.keys():
                assert new[column] == (None if old[column] is None else "video")
            if name != "anonymous_profiles":
                assert new["category_taxonomy_version"] == TAXONOMY_VERSION
    assert current_revision(database) == HEAD

    command.downgrade(database.config, CURRENT)
    assert current_revision(database) == CURRENT
    downgraded = snapshot(database)
    assert all(
        not (LEGACY_SNAPSHOT_STATE.keys() & row.keys()) for row in downgraded["usage_metrics"]
    )
    assert downgraded == {
        **after,
        "anonymous_profiles": [
            {key: value for key, value in row.items() if key != "display_name"}
            for row in after["anonymous_profiles"]
        ],
        "focus_sessions": [
            {key: value for key, value in row.items() if key not in LEGACY_FOCUS_STATE}
            for row in after["focus_sessions"]
        ],
        "usage_metrics": [
            {key: value for key, value in row.items() if key not in LEGACY_SNAPSHOT_STATE}
            for row in after["usage_metrics"]
        ],
    }
    command.upgrade(database.config, "head")
    assert snapshot(database) == after
    assert current_revision(database) == HEAD


def test_upgrade_from_0003_preserves_existing_response_events(
    migration_database,
) -> None:
    database = migration_database

    command.upgrade(database.config, LEGACY)
    seeded = seed_legacy(database, ["study"])
    command.upgrade(database.config, CATEGORY_REVISION)

    profile_id = seeded[0]["profile"]
    intention_id = seeded[0]["intention"]
    metric_id = seeded[0]["metric"]
    intervention_id = uuid4()
    event_ids = [uuid4(), uuid4()]

    interventions = reflect(database.engine, "interventions")
    response_events = reflect(
        database.engine,
        "intervention_response_events",
    )

    with database.engine.begin() as connection:
        connection.execute(
            interventions.insert().values(
                id=intervention_id,
                profile_id=profile_id,
                intention_id=intention_id,
                usage_metric_id=metric_id,
                strategy_name="rules",
                strategy_version="rules-v1.1",
                score=0.9,
                reason_code="migration_test",
                message="Migration test intervention",
                explanation="Existing intervention used by migration tests",
                status="ACCEPTED",
                generated_at=INSTANT,
                responded_at=INSTANT + timedelta(minutes=2),
                postponed_until=None,
            )
        )

        connection.execute(
            response_events.insert(),
            [
                {
                    "id": event_ids[0],
                    "profile_id": profile_id,
                    "intervention_id": intervention_id,
                    "action": "POSTPONED",
                    "responded_at": INSTANT + timedelta(minutes=1),
                    "postponed_until": INSTANT + timedelta(minutes=10),
                },
                {
                    "id": event_ids[1],
                    "profile_id": profile_id,
                    "intervention_id": intervention_id,
                    "action": "ACCEPTED",
                    "responded_at": INSTANT + timedelta(minutes=2),
                    "postponed_until": None,
                },
            ],
        )

    with database.engine.connect() as connection:
        before = {
            row["id"]: dict(row)
            for row in connection.execute(
                sa.select(response_events).order_by(response_events.c.id)
            ).mappings()
        }

    assert current_revision(database) == CATEGORY_REVISION
    assert set(before) == set(event_ids)
    assert "client_response_id" not in response_events.c

    command.upgrade(database.config, HEAD)

    assert current_revision(database) == HEAD

    migrated_events = reflect(
        database.engine,
        "intervention_response_events",
    )

    with database.engine.connect() as connection:
        after = {
            row["id"]: dict(row)
            for row in connection.execute(
                sa.select(migrated_events).order_by(migrated_events.c.id)
            ).mappings()
        }

    assert set(after) == set(before)

    for event_id, original in before.items():
        for column, original_value in original.items():
            assert after[event_id][column] == original_value

    generated_ids = {event["client_response_id"] for event in after.values()}

    assert None not in generated_ids
    assert len(generated_ids) == len(event_ids)

    inspector = sa.inspect(database.engine)
    columns = {
        column["name"]: column for column in inspector.get_columns("intervention_response_events")
    }

    assert columns["client_response_id"]["nullable"] is False

    unique_constraints = inspector.get_unique_constraints("intervention_response_events")

    assert any(
        constraint["name"] == "uq_response_profile_client_response_id"
        and constraint["column_names"] == ["profile_id", "client_response_id"]
        for constraint in unique_constraints
    )


@pytest.mark.parametrize(
    ("name", "column"),
    [
        ("intentions", "category"),
        ("focus_sessions", "category"),
        ("usage_metrics", "observed_category"),
        ("usage_metrics", "declared_category"),
    ],
)
def test_empty_current_categories_are_normalized_without_relabeling_versions(
    migration_database, name, column
):
    database = migration_database
    command.upgrade(database.config, LEGACY)
    seed_legacy(database, ["work"])
    command.upgrade(database.config, CURRENT)
    table = reflect(database.engine, name)
    with database.engine.begin() as connection:
        connection.execute(table.update().values({column: " \t\n "}))
    before = snapshot(database)
    command.upgrade(database.config, "head")
    after = snapshot(database)
    for table_name in TABLES:
        assert len(before[table_name]) == len(after[table_name])
        for old, new in zip(before[table_name], after[table_name], strict=True):
            expected = {**old, column: "unknown"} if table_name == name else old
            if table_name == "usage_metrics":
                expected = {**expected, **LEGACY_SNAPSHOT_STATE}
            elif table_name == "focus_sessions":
                expected = {**expected, **LEGACY_FOCUS_STATE}
            elif table_name == "anonymous_profiles":
                expected = {**expected, "display_name": None}
            assert new == expected
    assert current_revision(database) == HEAD


@pytest.mark.parametrize(
    ("name", "column"),
    [
        ("intentions", "category"),
        ("focus_sessions", "category"),
        ("usage_metrics", "observed_category"),
        ("usage_metrics", "declared_category"),
    ],
)
def test_unknown_current_category_aborts_without_partial_normalization(
    migration_database, name, column, caplog
):
    database = migration_database
    command.upgrade(database.config, LEGACY)
    seed_legacy(database, ["work"])
    command.upgrade(database.config, CURRENT)
    with database.engine.begin() as connection:
        # A valid non-normalized value must remain untouched if a different guard fails.
        connection.execute(
            reflect(database.engine, "intentions").update().values(category=" STUDY ")
        )
        connection.execute(
            reflect(database.engine, name).update().values({column: "PRIVATE_CURRENT_TEXT"})
        )
    before = snapshot(database)
    with pytest.raises(RuntimeError) as error:
        command.upgrade(database.config, "head")
    assert f"{name}.{column}: 1 non-migratable rows" in str(error.value)
    assert "PRIVATE_CURRENT_TEXT" not in str(error.value)
    assert "PRIVATE_CURRENT_TEXT" not in caplog.text
    assert current_revision(database) == CURRENT
    assert snapshot(database) == before


@pytest.mark.parametrize("name", ["intentions", "focus_sessions", "usage_metrics"])
@pytest.mark.parametrize(
    "version", ["categories-provisional-v2", " categories-provisional-v1 ", ""]
)
def test_unknown_current_taxonomy_is_not_relabelled_or_partially_normalized(
    migration_database, name, version
):
    database = migration_database
    command.upgrade(database.config, LEGACY)
    seed_legacy(database, ["work"])
    command.upgrade(database.config, CURRENT)
    with database.engine.begin() as connection:
        connection.execute(
            reflect(database.engine, "intentions").update().values(category=" STUDY ")
        )
        connection.execute(
            reflect(database.engine, name).update().values(category_taxonomy_version=version)
        )
    before = snapshot(database)
    with pytest.raises(RuntimeError) as error:
        command.upgrade(database.config, "head")
    assert f"{name}.category_taxonomy_version: 1 unsupported rows" in str(error.value)
    if version:
        assert version not in str(error.value)
    assert current_revision(database) == CURRENT
    assert snapshot(database) == before


def test_downgrade_restores_insertable_0001_schema_and_reupgrade_keeps_canonical_values(
    migration_database,
):
    database = migration_database
    command.upgrade(database.config, LEGACY)
    expected = seed_legacy(database, [" STUDY ", "\tWoRK\n"])
    before = snapshot(database)
    command.upgrade(database.config, "head")
    assert_migrated(database, expected, before)
    canonical = snapshot(database)
    command.downgrade(database.config, LEGACY)
    assert current_revision(database) == LEGACY
    reverted = snapshot(database)
    for name in TABLES:
        assert len(reverted[name]) == len(canonical[name])
    assert {row["activity"] for row in reverted["focus_sessions"]} == {"study", "work"}
    assert {row["category"] for row in reverted["intentions"]} == {"study", "work"}
    assert {row["title"] for row in reverted["intentions"]} == {""}
    assert {row["activity_category"] for row in reverted["usage_metrics"]} == {"study", "work"}
    # New writes supply the required original columns after downgrade.
    expected.extend(seed_legacy(database, ["rest"]))
    before_reupgrade = snapshot(database)
    command.upgrade(database.config, "head")
    assert_migrated(database, expected, before_reupgrade)


async def assert_ready(database, monkeypatch):
    engine = create_async_engine(database.url, connect_args={"connect_timeout": 3})
    factory = async_sessionmaker(engine)

    async def database_session():
        async with factory() as session:
            yield session

    try:
        with monkeypatch.context() as overrides:
            overrides.setitem(app.dependency_overrides, get_db, database_session)
            async with httpx.AsyncClient(
                transport=httpx.ASGITransport(app=app), base_url="http://test"
            ) as client:
                response = await client.get("/api/v1/ready")
        assert settings.expected_db_revision == HEAD
        assert response.status_code == 200
        assert response.json() == {"status": "ready"}
    finally:
        await engine.dispose()


async def test_new_installation_reaches_configured_head_current_and_readiness(
    migration_database, monkeypatch
):
    database = migration_database
    await asyncio.to_thread(command.upgrade, database.config, "head")
    assert current_revision(database) == settings.expected_db_revision == HEAD
    command.current(database.config)
    assert HEAD in database.config.stdout.getvalue()
    assert "(head)" in database.config.stdout.getvalue()
    await assert_ready(database, monkeypatch)
    # 0003 -> 0002 has the same insertable schema; it does not erase normalization.
    await asyncio.to_thread(command.downgrade, database.config, CURRENT)
    assert current_revision(database) == CURRENT
    await asyncio.to_thread(command.upgrade, database.config, "head")
    await assert_ready(database, monkeypatch)
