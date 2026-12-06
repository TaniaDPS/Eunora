"""Validation for the opt-in, versioned capture contract; no detection policy."""

from uuid import UUID

from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.errors import AppError, ConflictError
from app.domain.enums import ConsentAction, ConsentType, DetectionContextType
from app.models import ConsentEvent, FocusSession, UsageMetric
from app.schemas.mvp import UsageMetricCreate
from app.services.consents import (
    latest_consent_event,
    resolve_consent_state,
    usage_metrics_notice_versions,
)
from app.services.focus import focus_events, utc, work_intervals


async def validate_capture_consent(
    db: AsyncSession, profile_id: UUID, payload: UsageMetricCreate
) -> None:
    """Called under the profile lock, after checking consent at reception.

    Historical clients retain their existing ingest/BE-2 evidence policy.
    Versioned captures require consent at the start of capture and cannot
    upload evidence from a previous epoch after a revocation/regrant.
    Repeated grants of the same notice do not interrupt an authorization epoch.
    """
    if payload.capture_context is None:
        return
    expanded = payload.capture_context in {"general_usage_v1", "unknown_v1"}
    versions: tuple[str, ...]
    if expanded:
        if not settings.general_usage_capture_enabled:
            raise AppError(
                403, "general_usage_capture_disabled", "General usage capture is disabled"
            )
        versions = (settings.usage_metrics_general_notice_version,)
        at_reception = await latest_consent_event(
            db, profile_id, ConsentType.USAGE_METRICS_PROCESSING
        )
        if not resolve_consent_state(
            at_reception,
            ConsentType.USAGE_METRICS_PROCESSING,
            required_version=settings.usage_metrics_general_notice_version,
        ).is_active:
            raise AppError(
                403, "general_usage_consent_required", "Explicit general usage consent is required"
            )
    else:
        versions = usage_metrics_notice_versions()
    at_start = await latest_consent_event(
        db, profile_id, ConsentType.USAGE_METRICS_PROCESSING, as_of=payload.window_start
    )
    if (
        not resolve_consent_state(at_start, ConsentType.USAGE_METRICS_PROCESSING).is_active
        or at_start is None
        or at_start.notice_version not in versions
    ):
        raise AppError(403, "usage_capture_not_authorized", "Capture started without consent")
    restriction = await db.scalar(
        select(ConsentEvent.id)
        .where(
            ConsentEvent.profile_id == profile_id,
            ConsentEvent.consent_type == ConsentType.USAGE_METRICS_PROCESSING,
            ConsentEvent.occurred_at > payload.window_start,
            or_(
                ConsentEvent.action != ConsentAction.GRANTED,
                ConsentEvent.notice_version.not_in(versions),
            ),
        )
        .limit(1)
    )
    if restriction is not None:
        raise AppError(
            403, "usage_capture_not_authorized", "Capture predates a consent restriction"
        )


async def validate_general_focus_boundary(
    db: AsyncSession, profile_id: UUID, payload: UsageMetricCreate
) -> None:
    sessions = await db.scalars(
        select(FocusSession).where(
            FocusSession.profile_id == profile_id,
            FocusSession.started_at < payload.window_end,
            or_(FocusSession.ended_at.is_(None), FocusSession.ended_at > payload.window_start),
        )
    )
    for session in sessions:
        timeline = await focus_events(db, profile_id, session.id)
        if session.timing_version == "focus-v1" and timeline:
            intervals = work_intervals(session, timeline, payload.window_end)
        else:
            # Legacy sessions have no phase evidence. Reserve their known span
            # conservatively rather than relabel it as everyday capture.
            end = utc(session.ended_at) if session.ended_at else payload.window_end
            intervals = [(utc(session.started_at), end)]
        if any(
            start < payload.window_end and end > payload.window_start for start, end in intervals
        ):
            raise ConflictError("General usage window intersects focus work; split at the boundary")


async def validate_general_partition(
    db: AsyncSession, profile_id: UUID, payload: UsageMetricCreate
) -> None:
    """Different category rows may share exactly one aggregate window."""
    rows = await db.scalars(
        select(UsageMetric).where(
            UsageMetric.profile_id == profile_id,
            UsageMetric.window_start < payload.window_end,
            UsageMetric.window_end > payload.window_start,
        )
    )
    total = payload.observed_duration_seconds
    for row in rows:
        if (
            row.context_type != DetectionContextType.GENERAL_USAGE_V1
            or row.category_taxonomy_version != payload.category_taxonomy_version.value
            or utc(row.window_start) != payload.window_start
            or utc(row.window_end) != payload.window_end
            or row.coverage_complete != payload.coverage_complete
        ):
            raise ConflictError("General usage overlaps an incompatible capture window")
        total += row.observed_duration_seconds
    if total > (payload.window_end - payload.window_start).total_seconds():
        raise ConflictError("Category durations exceed the capture window")
