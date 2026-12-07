from collections import defaultdict
from datetime import UTC, datetime, timedelta
from statistics import median
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from sqlalchemy import and_, case, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import ConflictError, NotFoundError
from app.domain.enums import ConsentType, DetectionContextType, FocusOutcome, InterventionStatus
from app.domain.intervention_frequency import effective_intervention_limit
from app.domain.personal_messages import TRIGGER_BITS, MessageTrigger
from app.models import (
    AgendaItem,
    FocusEvent,
    FocusSession,
    Goal,
    GoalTask,
    GuidingIntention,
    Intervention,
    InterventionPreference,
    PersonalMessage,
    UsageMetric,
)
from app.schemas.personal_messages import PersonalMessageRead
from app.schemas.support import SupportContextQuery, SupportContextRead, SupportRecommendation
from app.services.consents import consent_is_active
from app.services.focus import utc, work_intervals
from app.services.general_usage_rules import GENERAL_RULES_VERSION, general_delivery_filter
from app.services.goals import owned_goal
from app.services.metrics import intervention_delivery_allowed, support_delivery_allowed


async def focus_recommendation(
    db: AsyncSession, profile_id: UUID, now: datetime, zone: str
) -> SupportRecommendation:
    try:
        local_zone = ZoneInfo(zone)
    except (ZoneInfoNotFoundError, ValueError):
        return SupportRecommendation(
            reason="Revisa la zona horaria antes de consultar el historial."
        )
    sessions = list(
        await db.scalars(
            select(FocusSession)
            .where(
                FocusSession.profile_id == profile_id,
                FocusSession.timing_version == "focus-v1",
                FocusSession.outcome == FocusOutcome.COMPLETED,
                FocusSession.started_at >= now - timedelta(days=14),
                FocusSession.ended_at <= now,
            )
            .order_by(FocusSession.ended_at.desc(), FocusSession.id.desc())
            .limit(100)
        )
    )
    events: dict[UUID, list[FocusEvent]] = defaultdict(list)
    if sessions:
        captured_events = list(
            await db.scalars(
                select(FocusEvent)
                .where(
                    FocusEvent.profile_id == profile_id,
                    FocusEvent.focus_session_id.in_([s.id for s in sessions]),
                )
                .order_by(FocusEvent.focus_session_id, FocusEvent.sequence)
                .limit(20_001)
            )
        )
        if len(captured_events) > 20_000:
            return SupportRecommendation(
                source="focus_events", reason="Hay demasiados eventos para una sugerencia acotada."
            )
        for event in captured_events:
            events[event.focus_session_id].append(event)
    spans, days = [], set()
    for session in sessions:
        timeline = events[session.id]
        if not timeline or timeline[0].action != "start" or timeline[-1].action != "completed":
            continue
        intervals = work_intervals(session, timeline, now)
        if intervals:
            spans.append(max((end - start).total_seconds() for start, end in intervals))
            days.add(utc(session.started_at).astimezone(local_zone).date())
    result = SupportRecommendation(
        source="focus_events",
        sample_size=len(spans),
        observed_days=len(days),
        reason=(
            "Faltan tres sesiones completas con tiempo conocido en al menos dos fechas "
            "de los últimos 14 días."
        ),
    )
    if len(spans) >= 3 and len(days) >= 2:
        result.focus_minutes = max(10, min(60, int((median(spans) / 60 + 2.5) // 5) * 5))
        result.break_minutes = max(3, min(15, (result.focus_minutes + 2) // 5))
        result.reason = (
            f"Regla: mediana del mayor tramo continuo de trabajo de {len(spans)} sesiones "
            f"en {len(days)} fechas de los últimos 14 días (hasta 100 sesiones). "
            "Descanso del 20 %. Es una referencia descriptiva, no una duración óptima aprendida."
        )
    return result


async def context_support(
    db: AsyncSession, profile_id: UUID, payload: SupportContextQuery
) -> SupportContextRead:
    now = datetime.now(UTC)
    goal_id = payload.goal_id
    if goal_id is not None:
        goal = await owned_goal(db, profile_id, goal_id)
        if goal.archived_at is not None:
            raise ConflictError("An archived goal cannot supply the current context")
    current_intention = await db.scalar(
        select(GuidingIntention.id).where(
            GuidingIntention.profile_id == profile_id, GuidingIntention.ended_at.is_(None)
        )
    )
    metric = None
    intervention = None
    if payload.intervention_id is not None:
        intervention = await db.scalar(
            select(Intervention).where(
                Intervention.profile_id == profile_id,
                Intervention.id == payload.intervention_id,
            )
        )
        if intervention is None:
            raise NotFoundError("Intervention")
        metric = await db.scalar(
            select(UsageMetric).where(
                UsageMetric.profile_id == profile_id, UsageMetric.id == intervention.usage_metric_id
            )
        )
        if metric is not None:
            if metric.guiding_intention_id != current_intention:
                current_intention = None
            if metric.focus_session_id is not None:
                goal_id = await db.scalar(
                    select(Goal.id)
                    .select_from(FocusSession)
                    .outerjoin(
                        AgendaItem,
                        and_(
                            AgendaItem.id == FocusSession.agenda_item_id,
                            AgendaItem.profile_id == profile_id,
                        ),
                    )
                    .join(
                        GoalTask,
                        GoalTask.id
                        == func.coalesce(FocusSession.goal_task_id, AgendaItem.goal_task_id),
                    )
                    .join(Goal, Goal.id == GoalTask.goal_id)
                    .where(
                        Goal.profile_id == profile_id,
                        GoalTask.profile_id == profile_id,
                        FocusSession.profile_id == profile_id,
                        FocusSession.id == metric.focus_session_id,
                        Goal.archived_at.is_(None),
                        GoalTask.archived_at.is_(None),
                    )
                )
    preference = await db.get(InterventionPreference, profile_id)
    result = SupportContextRead(
        message_reason="no_matching_message",
        max_messages_per_24_hours=(
            effective_intervention_limit(preference.max_per_24_hours)
            if preference is not None
            else 0
        ),
        recommendation=SupportRecommendation(
            reason="No hay evidencia suficiente para sugerir una duración."
        ),
    )
    if preference is None or not support_delivery_allowed(preference, now):
        result.message_reason = "preferences_disabled"
        result.recommendation.reason = (
            "Las sugerencias están deshabilitadas o pausadas por tus preferencias."
        )
        return result
    triggers = [payload.trigger]
    if intervention is not None:
        if intervention.strategy_version == GENERAL_RULES_VERSION and (
            not intervention_delivery_allowed(preference, now)
            or await db.scalar(
                select(Intervention.id).where(
                    Intervention.id == intervention.id,
                    Intervention.profile_id == profile_id,
                    await general_delivery_filter(db, profile_id, preference, now),
                )
            )
            is None
        ):
            result.message_reason = "context_unavailable"
            return result
        due = intervention.status == InterventionStatus.PENDING or (
            intervention.status == InterventionStatus.POSTPONED
            and intervention.postponed_until is not None
            and utc(intervention.postponed_until) <= now
        )
        if (
            not due
            or metric is None
            or not await consent_is_active(db, profile_id, ConsentType.USAGE_METRICS_PROCESSING)
        ):
            result.message_reason = "context_unavailable"
            return result
        deviation = (
            metric.divergence_detected
            and metric.context_type != DetectionContextType.NONE
            and preference.intention_deviation_enabled
        )
        if payload.trigger == MessageTrigger.INTENTION_DEVIATION and not deviation:
            result.message_reason = "context_unavailable"
            return result
        if payload.trigger == MessageTrigger.INTERVENTION and deviation:
            triggers.insert(0, MessageTrigger.INTENTION_DEVIATION)
        result.recommendation = SupportRecommendation(
            source="usage_metric",
            sample_size=1,
            reason=(
                "La ventana no tiene cobertura completa o no alcanza 15 minutos observados; "
                "no se propone una pausa."
            ),
        )
        if metric.coverage_complete is True and metric.observed_duration_seconds >= 900:
            result.recommendation.break_minutes = 3
            result.recommendation.reason = (
                "Regla explícita: esta ventana con cobertura completa registra al menos 15 minutos "
                "de uso; propone una pausa opcional de tres minutos. "
                "No demuestra cansancio ni uso del día completo."
            )
    else:
        result.recommendation = await focus_recommendation(
            db, profile_id, now, preference.time_zone
        )
    masks = [PersonalMessage.triggers_mask.op("&")(TRIGGER_BITS[t]) != 0 for t in triggers]
    message = await db.scalar(
        select(PersonalMessage)
        .where(
            PersonalMessage.profile_id == profile_id,
            PersonalMessage.active.is_(True),
            or_(*masks),
            or_(PersonalMessage.goal_id.is_(None), PersonalMessage.goal_id == goal_id),
            or_(
                PersonalMessage.intention_id.is_(None),
                PersonalMessage.intention_id == current_intention,
            ),
            PersonalMessage.id.not_in(payload.excluded_message_ids),
        )
        .order_by(
            (
                case((PersonalMessage.goal_id.is_not(None), 2), else_=0)
                + case((PersonalMessage.intention_id.is_not(None), 1), else_=0)
            ).desc(),
            case((masks[0], 1), else_=0).desc(),
            PersonalMessage.created_at,
            PersonalMessage.id,
        )
        .limit(1)
    )
    if message is not None:
        result.message = PersonalMessageRead.model_validate(message)
        result.message_trigger = next(t for t in triggers if t in message.triggers)
        result.message_reason = (
            "goal_and_intention"
            if message.goal_id and message.intention_id
            else "goal"
            if message.goal_id
            else "intention"
            if message.intention_id
            else "general"
        )
    return result
