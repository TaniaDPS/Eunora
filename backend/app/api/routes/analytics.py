from datetime import date
from typing import Annotated, Literal

from fastapi import APIRouter, Query

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.responses import error_responses
from app.schemas.analytics import AnalyticsReport
from app.services.analytics import report

router = APIRouter(prefix="/analytics", tags=["analytics"])


@router.get("/report", response_model=AnalyticsReport, responses=error_responses(401, 422))
async def read_report(
    profile: CurrentProfile,
    db: DatabaseSession,
    time_zone: Annotated[str, Query(min_length=1, max_length=100)] = "UTC",
    start_date: date | None = None,
    end_date: date | None = None,
    period: Literal["today", "week", "month", "last_31_days"] = "week",
) -> AnalyticsReport:
    return await report(db, profile, start_date, end_date, time_zone, period)
