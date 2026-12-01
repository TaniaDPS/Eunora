from typing import Annotated

from fastapi import APIRouter, Response, Security, status
from fastapi.security import APIKeyHeader
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.core.errors import AppError
from app.models import ConsentEvent
from app.schemas.mvp import ConsentEventCreate, ConsentEventRead, ConsentStateRead, DeletionResult
from app.services.consents import current_consent_states
from app.services.consents import record_consent_event as record_consent
from app.services.privacy import lookup_deletion

router = APIRouter(prefix="/privacy")
deletion_scheme = APIKeyHeader(
    name="X-Deletion-Key", scheme_name="DeletionRecovery", auto_error=False
)


@router.get(
    "/deletion-receipt", response_model=DeletionResult, responses=error_responses(401, 404, 422)
)
async def recover_deletion(
    db: DatabaseSession,
    response: Response,
    recovery_key: Annotated[str | None, Security(deletion_scheme)],
) -> DeletionResult:
    if recovery_key is None:
        raise AppError(
            401,
            "deletion_key_required",
            "The private deletion key is required",
            headers={"Cache-Control": "no-store"},
        )
    try:
        deletion = await lookup_deletion(db, recovery_key)
    except ValueError:
        raise AppError(
            422,
            "invalid_deletion_key",
            "Invalid deletion key",
            headers={"Cache-Control": "no-store"},
        ) from None
    except AppError as error:
        error.headers = {**(error.headers or {}), "Cache-Control": "no-store"}
        raise
    response.headers["Cache-Control"] = "no-store"
    return DeletionResult(
        receipt_id=deletion.receipt_id,
        completed_at=deletion.completed_at,
        message="Profile deletion confirmed; no profile identity is retained in this receipt.",
    )


@router.post(
    "/consent-events",
    response_model=ConsentEventRead,
    status_code=status.HTTP_201_CREATED,
    dependencies=[profile_limit("consent-write", 30)],
    responses=error_responses(401, 409, 422, 429, 503),
)
async def record_consent_event(
    payload: ConsentEventCreate,
    profile: CurrentProfile,
    db: DatabaseSession,
) -> ConsentEvent:
    return await record_consent(db, profile.id, payload)


@router.get(
    "/consent-events",
    response_model=list[ConsentEventRead],
    responses={
        **PAGINATION_RESPONSES,
        **error_responses(401, 422),
    },
)
async def list_consent_events(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
) -> list[ConsentEvent]:
    """Return a bounded, deterministically ordered consent history.

    Default limit is 50; maximum limit is 100.
    All pagination headers are included in successful responses.
    """
    return await paginate_collection(
        db,
        select(ConsentEvent)
        .where(ConsentEvent.profile_id == profile.id)
        .order_by(
            ConsentEvent.occurred_at.desc(),
            ConsentEvent.id.desc(),
        ),
        pagination,
        response,
    )


@router.get(
    "/consents",
    response_model=list[ConsentStateRead],
    responses=error_responses(401),
)
async def get_consent_states(
    profile: CurrentProfile, db: DatabaseSession
) -> list[ConsentStateRead]:
    return await current_consent_states(db, profile.id)
