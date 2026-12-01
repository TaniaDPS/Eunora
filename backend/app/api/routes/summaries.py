from dataclasses import asdict

from fastapi import APIRouter

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.responses import error_responses
from app.schemas.mvp import WeeklySummary
from app.services.summaries import build_weekly_summary

router = APIRouter(prefix="/summaries")

SUMMARY_DATA_NOTE = (
    "Observed values are aggregated metrics supplied by Android; responses come from "
    "the user. No clinical conclusion or causality is inferred."
)


@router.get(
    "/weekly",
    response_model=WeeklySummary,
    responses=error_responses(401),
)
async def weekly_summary(
    profile: CurrentProfile,
    db: DatabaseSession,
) -> WeeklySummary:
    result = await build_weekly_summary(
        db,
        profile.id,
    )

    return WeeklySummary(
        **asdict(result),
        data_note=SUMMARY_DATA_NOTE,
    )
