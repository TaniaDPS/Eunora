from time import perf_counter
from typing import Annotated

from fastapi import APIRouter, BackgroundTasks, Depends, Request, Response, status
from sqlalchemy import select

from app.api.dependencies import CurrentProfile, DatabaseSession
from app.api.pagination import PAGINATION_RESPONSES, Pagination, paginate_collection
from app.api.rate_limits import profile_limit
from app.api.responses import error_responses
from app.core.config import settings
from app.models import UsageMetric
from app.schemas.mvp import UsageMetricCreate, UsageMetricRead, UsageMetricResult
from app.services.detection import DetectionStrategy, get_detection_strategy
from app.services.metrics import record_metric_and_detect
from app.services.shadow_prediction import predict_after_response

router = APIRouter(prefix="/usage-metrics")


@router.post(
    "",
    response_model=UsageMetricResult,
    status_code=status.HTTP_201_CREATED,
    description=(
        "Store an owner-scoped aggregate idempotently. Use capture_context=general_usage_v1 "
        "for explicit everyday usage and opt-in rules-general-v1 interventions; these records "
        "never create v1 training features. focus_work_v1 requires an existing work interval; "
        "unknown_v1 preserves "
        "uncertain context. Legacy bodies retain their original context semantics."
        " General and unknown versioned capture require explicit expanded consent and "
        "GENERAL_USAGE_CAPTURE_ENABLED, disabled by default."
    ),
    dependencies=[profile_limit("metric-write", 240)],
    responses={
        200: {
            "model": UsageMetricResult,
            "description": "Identical idempotent replay",
        },
        **error_responses(401, 403, 404, 409, 422, 429, 503),
    },
)
async def record_usage_metric(
    payload: UsageMetricCreate,
    profile: CurrentProfile,
    db: DatabaseSession,
    response: Response,
    background_tasks: BackgroundTasks,
    request: Request,
    strategy: Annotated[DetectionStrategy, Depends(get_detection_strategy)],
) -> UsageMetricResult:
    started = perf_counter()
    result = await record_metric_and_detect(db, profile, payload, strategy)
    telemetry = getattr(request.app.state, "telemetry", None)
    if telemetry is not None:
        telemetry.metric_processing.labels(settings.detection_backend).observe(
            perf_counter() - started
        )
        if not result.replayed:
            outcome = (
                "unavailable"
                if result.metric.detection_reason == "strategy_unavailable"
                else "intervene"
                if result.metric.divergence_detected
                else "abstain"
            )
            telemetry.detection_results.labels(settings.detection_backend, outcome).inc()
    if result.replayed:
        response.status_code = status.HTTP_200_OK
    if result.shadow_captured and result.intervention is not None:
        background_tasks.add_task(predict_after_response, profile.id, result.intervention.id)
    return UsageMetricResult(
        metric=result.metric,
        intervention=result.intervention,
        replayed=result.replayed,
    )


@router.get(
    "",
    response_model=list[UsageMetricRead],
    responses={
        **PAGINATION_RESPONSES,
        **error_responses(401, 422),
    },
)
async def list_usage_metrics(
    profile: CurrentProfile,
    db: DatabaseSession,
    pagination: Pagination,
    response: Response,
) -> list[UsageMetric]:
    return await paginate_collection(
        db,
        select(UsageMetric)
        .where(UsageMetric.profile_id == profile.id)
        .order_by(UsageMetric.window_end.desc(), UsageMetric.id.desc()),
        pagination,
        response,
    )
