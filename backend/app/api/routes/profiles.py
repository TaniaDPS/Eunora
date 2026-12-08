from typing import Annotated

from fastapi import APIRouter, Header, Response

from app.api.dependencies import CurrentAnonymousSession, CurrentProfile, DatabaseSession
from app.api.responses import error_responses
from app.core.errors import AppError
from app.models.accounts import Account
from app.schemas.mvp import (
    DeletionResult,
    DisplayNameUpdate,
    ImprovementAreasUpdate,
    ProfileRead,
)
from app.schemas.privacy import ProfileExport
from app.services.ownership import lock_owner
from app.services.privacy import delete_profile_data, deletion_key_hash
from app.services.profile_export import export_profile

router = APIRouter(prefix="/profiles/me")


@router.get(
    "",
    response_model=ProfileRead,
    responses=error_responses(401),
)
async def get_profile(profile: CurrentProfile) -> ProfileRead:
    return ProfileRead.model_validate(profile)


@router.put(
    "/display-name",
    response_model=ProfileRead,
    responses=error_responses(401, 403, 422),
)
async def update_display_name(
    payload: DisplayNameUpdate, profile: CurrentProfile, db: DatabaseSession
) -> ProfileRead:
    await lock_owner(db, profile.id)
    if await db.get(Account, profile.id) is None:
        raise AppError(403, "account_required", "El apodo anónimo permanece en el dispositivo.")
    profile.display_name = payload.display_name
    await db.commit()
    await db.refresh(profile)
    return ProfileRead.model_validate(profile)


@router.put(
    "/improvement-areas",
    response_model=ProfileRead,
    responses=error_responses(401, 422),
)
async def update_improvement_areas(
    payload: ImprovementAreasUpdate,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> ProfileRead:
    profile.improvement_areas = [area.value for area in payload.improvement_areas]
    await db.commit()
    await db.refresh(profile)
    return ProfileRead.model_validate(profile)


@router.delete(
    "",
    response_model=DeletionResult,
    responses=error_responses(401, 404, 409, 422),
)
async def delete_profile(
    profile: CurrentProfile,
    db: DatabaseSession,
    response: Response,
    recovery_key: Annotated[str | None, Header(alias="X-Deletion-Key")] = None,
) -> DeletionResult:
    if recovery_key is not None:
        try:
            deletion_key_hash(recovery_key)
        except ValueError:
            raise AppError(
                422, "invalid_deletion_key", "A canonical random deletion key is required"
            ) from None
    deletion = await delete_profile_data(db, profile, recovery_key)
    response.headers["Cache-Control"] = "no-store"
    return DeletionResult(
        receipt_id=deletion.receipt_id,
        completed_at=deletion.completed_at,
        message="All data associated with the anonymous profile was deleted.",
    )


@router.get("/export", response_model=ProfileExport, responses=error_responses(401, 404, 413))
async def personal_export(
    session: CurrentAnonymousSession, db: DatabaseSession, response: Response
) -> ProfileExport:
    response.headers["Cache-Control"] = "no-store"
    response.headers["Content-Disposition"] = 'attachment; filename="eunora-profile.json"'
    return await export_profile(db, session.profile_id, session.id)
