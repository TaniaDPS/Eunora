import asyncio
import os
import sys
from collections.abc import AsyncIterator

import httpx
import pytest
import pytest_asyncio
from alembic.config import Config
from sqlalchemy import text
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)

from alembic import command
from app import models  # noqa: F401
from app.core.config import settings
from app.db.base import Base
from app.db.session import get_db
from app.main import app
from scripts.local_database import require_local_database


@pytest.fixture(scope="session")
def event_loop_policy() -> asyncio.AbstractEventLoopPolicy:
    if sys.platform == "win32":
        return asyncio.WindowsSelectorEventLoopPolicy()
    return asyncio.DefaultEventLoopPolicy()


def _integration_url() -> str:
    require_local_database(
        settings.database_host,
        settings.database_port,
        settings.postgres_db,
        os.getenv("EUNORA_POSTGRES_CONTAINER", ""),
        os.getenv("DATABASE_URL", ""),
    )
    if settings.app_env != "test" or settings.database_host != "127.0.0.1":
        raise RuntimeError("Integration tests require an isolated loopback PostgreSQL instance")
    configured_name = os.getenv("TEST_POSTGRES_DB", f"{settings.postgres_db}_test")
    if configured_name != settings.postgres_db:
        raise ValueError("Test database must match the isolated database")
    url = settings.database_url_for(configured_name)
    database_name = make_url(url).database or ""
    if not database_name.endswith("_test"):
        raise RuntimeError("TEST_POSTGRES_DB must end in '_test'")
    return url


@pytest_asyncio.fixture(scope="session")
async def integration_engine() -> AsyncIterator[AsyncEngine]:
    url = _integration_url()
    engine = create_async_engine(url, connect_args={"connect_timeout": 3})
    async with engine.begin() as connection:
        await connection.run_sync(Base.metadata.drop_all)
        await connection.execute(text("DROP TABLE IF EXISTS alembic_version"))

    alembic_config = Config("alembic.ini")
    alembic_config.attributes["configure_logging"] = False
    alembic_config.set_main_option("sqlalchemy.url", url.replace("%", "%%"))
    await asyncio.to_thread(command.upgrade, alembic_config, "head")
    yield engine
    await asyncio.to_thread(command.downgrade, alembic_config, "base")
    await engine.dispose()


@pytest_asyncio.fixture
async def session_factory(
    integration_engine: AsyncEngine,
) -> async_sessionmaker[AsyncSession]:
    return async_sessionmaker(integration_engine, expire_on_commit=False)


@pytest_asyncio.fixture
async def client(
    session_factory: async_sessionmaker[AsyncSession],
) -> AsyncIterator[httpx.AsyncClient]:
    async def override_get_db() -> AsyncIterator[AsyncSession]:
        async with session_factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as test_client:
        yield test_client
    app.dependency_overrides.clear()


def pytest_collection_modifyitems(items: list[pytest.Item]) -> None:
    if os.getenv("RUN_INTEGRATION") == "1":
        return
    marker = pytest.mark.skip(reason="set RUN_INTEGRATION=1 to run PostgreSQL integration tests")
    for item in items:
        if "integration" in item.keywords:
            item.add_marker(marker)
