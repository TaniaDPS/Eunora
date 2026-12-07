from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Depends, Response
from pydantic import ValidationError
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.preconditions import require_unchanged
from app.api.responses import error_responses
from app.core.errors import AppError, NotFoundError
from app.models import AnonymousProfile, InterventionPreference
from app.schemas.mvp import (
    InterventionPreferencePatch,
    InterventionPreferenceRead,
    InterventionPreferenceUpdate,
)

router = APIRouter(
    dependencies=[Depends(require_unchanged)], prefix="/profiles/me/intervention-preferences"
)


@router.get(
    "",
    response_model=InterventionPreferenceRead,
    responses=error_responses(401, 404, 422),
)
async def get_preferences(
    profile: CurrentProfile, db: DatabaseSession, response: Response
) -> InterventionPreference:
    response.headers["Cache-Control"] = "no-store"
    preference = await db.get(InterventionPreference, profile.id)
    if preference is None:
        raise NotFoundError("Intervention preferences")
    return preference


@router.put(
    "",
    response_model=InterventionPreferenceRead,
    responses=error_responses(401, 422),
)
async def update_preferences(
    payload: InterventionPreferenceUpdate,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> InterventionPreference:
    # Frequency-only PUTs must not clear pause, quiet hours or time zone. Full
    # historical PUTs retain their original replacement semantics below.
    if payload.model_fields_set == {"max_per_24_hours"}:
        return await _save_preferences(payload.model_dump(exclude_unset=True), profile, db)
    # Legacy PUT replaces its original five fields; omitted additive fields survive.
    values = payload.model_dump()
    for field in (
        "suggestions_enabled",
        "intention_deviation_enabled",
        "support_style",
        "notifications_enabled",
        "recreational_daily_limit_seconds",
        "rest_start",
        "rest_end",
        "rest_minimum_usage_seconds",
    ):
        if field not in payload.model_fields_set:
            values.pop(field)
    return await _save_preferences(values, profile, db)


@router.patch(
    "",
    response_model=InterventionPreferenceRead,
    responses=error_responses(401, 404, 409, 422),
)
async def patch_preferences(
    payload: InterventionPreferencePatch,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> InterventionPreference:
    return await _save_preferences(payload.model_dump(exclude_unset=True), profile, db)


async def _save_preferences(
    values: dict[str, Any], profile: CurrentProfile, db: DatabaseSession
) -> InterventionPreference:
    # Same serialization boundary as activation, metrics and consent changes.
    await db.scalar(
        select(AnonymousProfile.id).where(AnonymousProfile.id == profile.id).with_for_update()
    )
    preference = await db.get(InterventionPreference, profile.id)
    if preference is None:
        preference = InterventionPreference(
            profile_id=profile.id, **InterventionPreferenceUpdate().model_dump()
        )
        db.add(preference)
    merged = {
        field: getattr(preference, field) for field in InterventionPreferenceUpdate.model_fields
    }
    if merged["paused_until"] is not None and merged["paused_until"].tzinfo is None:
        # SQLite fixtures strip timezone information from persisted UTC timestamps.
        merged["paused_until"] = merged["paused_until"].replace(tzinfo=UTC)
    try:
        InterventionPreferenceUpdate.model_validate(merged | values)
    except ValidationError as exc:
        raise AppError(
            422, "validation_error", "Invalid combined intervention preferences"
        ) from exc
    if any(
        field in values and values[field] != getattr(preference, field)
        for field in (
            "time_zone",
            "recreational_daily_limit_seconds",
            "rest_start",
            "rest_end",
            "rest_minimum_usage_seconds",
        )
    ):
        preference.general_rules_valid_from = datetime.now(UTC)
    for field, value in values.items():
        setattr(preference, field, value)
    await db.commit()
    await db.refresh(preference)
    return preference
