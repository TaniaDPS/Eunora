from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from uuid import UUID

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.enums import FocusOutcome, InterventionStatus
from app.domain.requested_interventions import MANUAL_STRATEGY
from app.models import (
    FocusSession,
    Intervention,
    InterventionFeedback,
    InterventionResponseEvent,
    UsageMetric,
)


@dataclass(frozen=True, slots=True)
class WeeklySummaryData:
    period_start: datetime
    period_end: datetime
    observed_usage_seconds: int
    focus_sessions_started: int
    focus_sessions_completed: int
    interventions_generated: int
    interventions_accepted: int
    intentional_use_responses: int
    feedback_false_positives: int


async def build_weekly_summary(
    db: AsyncSession,
    profile_id: UUID,
    *,
    period_end: datetime | None = None,
) -> WeeklySummaryData:
    if period_end is None:
        period_end = datetime.now(UTC)
    elif period_end.tzinfo is None:
        raise ValueError("period_end must include timezone information")

    period_end = period_end.astimezone(UTC)
    period_start = period_end - timedelta(days=7)

    observed_usage = await db.scalar(
        select(func.coalesce(func.sum(UsageMetric.observed_duration_seconds), 0)).where(
            UsageMetric.profile_id == profile_id,
            UsageMetric.window_end >= period_start,
            UsageMetric.window_end < period_end,
        )
    )

    focus_started, focus_completed = (
        await db.execute(
            select(
                func.count(FocusSession.id)
                .filter(
                    FocusSession.started_at >= period_start,
                    FocusSession.started_at < period_end,
                )
                .label("focus_sessions_started"),
                func.count(FocusSession.id)
                .filter(
                    FocusSession.outcome == FocusOutcome.COMPLETED,
                    FocusSession.ended_at >= period_start,
                    FocusSession.ended_at < period_end,
                )
                .label("focus_sessions_completed"),
            ).where(
                FocusSession.profile_id == profile_id,
            )
        )
    ).one()

    interventions = await db.scalar(
        select(func.count(Intervention.id)).where(
            Intervention.profile_id == profile_id,
            Intervention.strategy_name != MANUAL_STRATEGY,
            Intervention.generated_at >= period_start,
            Intervention.generated_at < period_end,
        )
    )

    accepted, intentional = (
        await db.execute(
            select(
                func.count(InterventionResponseEvent.id)
                .filter(
                    InterventionResponseEvent.action == InterventionStatus.ACCEPTED,
                )
                .label("interventions_accepted"),
                func.count(InterventionResponseEvent.id)
                .filter(
                    InterventionResponseEvent.action == InterventionStatus.INTENTIONAL_USE,
                )
                .label("intentional_use_responses"),
            )
            .join(
                Intervention,
                (Intervention.id == InterventionResponseEvent.intervention_id)
                & (Intervention.profile_id == InterventionResponseEvent.profile_id),
            )
            .where(
                InterventionResponseEvent.profile_id == profile_id,
                Intervention.strategy_name != MANUAL_STRATEGY,
                InterventionResponseEvent.responded_at >= period_start,
                InterventionResponseEvent.responded_at < period_end,
            )
        )
    ).one()
    false_positives = await db.scalar(
        select(func.count(InterventionFeedback.id))
        .join(
            Intervention,
            (Intervention.id == InterventionFeedback.intervention_id)
            & (Intervention.profile_id == InterventionFeedback.profile_id),
        )
        .where(
            InterventionFeedback.profile_id == profile_id,
            Intervention.strategy_name != MANUAL_STRATEGY,
            InterventionFeedback.created_at >= period_start,
            InterventionFeedback.created_at < period_end,
            InterventionFeedback.false_positive.is_(True),
        )
    )

    return WeeklySummaryData(
        period_start=period_start,
        period_end=period_end,
        observed_usage_seconds=observed_usage or 0,
        focus_sessions_started=focus_started or 0,
        focus_sessions_completed=focus_completed or 0,
        interventions_generated=interventions or 0,
        interventions_accepted=accepted or 0,
        intentional_use_responses=intentional or 0,
        feedback_false_positives=false_positives or 0,
    )
