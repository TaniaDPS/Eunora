import logging
from typing import Annotated, Literal

from fastapi import APIRouter, Depends
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.responses import error_responses
from app.core.config import settings
from app.core.errors import AppError
from app.db.session import get_db

router = APIRouter()
logger = logging.getLogger(__name__)


@router.get("/health")
async def health() -> dict[str, Literal["ok"]]:
    return {"status": "ok"}


@router.get(
    "/ready",
    responses=error_responses(503),
)
async def readiness(
    db: Annotated[AsyncSession, Depends(get_db)],
) -> dict[str, Literal["ready"]]:
    try:
        revision = await db.scalar(text("SELECT version_num FROM alembic_version"))

    except SQLAlchemyError as exc:
        logger.exception("Database readiness check failed")
        raise AppError(503, "database_not_ready", "Database is not ready") from exc

    if revision != settings.expected_db_revision:
        raise AppError(
            503,
            "database_revision_mismatch",
            "Database migrations are not at the required revision",
        )

    return {"status": "ready"}
