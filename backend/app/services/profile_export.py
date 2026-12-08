"""A complete, versioned product export from one database snapshot. No credentials."""

from datetime import timedelta
from typing import Any
from uuid import UUID

from sqlalchemy import select, text
from sqlalchemy.ext.asyncio import AsyncSession

from app import models as m
from app.core.errors import AppError, NotFoundError
from app.db.base import utc_now
from app.schemas.privacy import ProfileExport
from app.services.consents import shadow_notice_is_current
from app.services.sessions import require_active_session

# Explicit allowlists: never introspect columns into a personal export.
COLLECTIONS: tuple[tuple[str, type[Any], str], ...] = (
    ("account", m.Account, "email created_at email_verified_at"),
    ("sessions", m.AnonymousSession, "created_at revoked_at"),
    (
        "intentions",
        m.Intention,
        "id category category_taxonomy_version starts_at ends_at status created_at",
    ),
    (
        "guiding_intentions",
        m.GuidingIntention,
        "id client_guiding_intention_id area statement_kind statement_key "
        "suggestion_frequency started_at ended_at created_at updated_at",
    ),
    (
        "goals",
        m.Goal,
        "id client_goal_id label_kind label_key title category timeframe_mode timeframe_date "
        "completed_at archived_at created_at updated_at",
    ),
    (
        "tasks",
        m.GoalTask,
        "id client_task_id goal_id label_kind label_key title position "
        "completed_at archived_at created_at updated_at",
    ),
    (
        "habits",
        m.Habit,
        "id client_habit_id goal_id label_kind label_key title category frequency_type "
        "weekdays_mask times_per_week scheduled_time time_zone is_active archived_at "
        "created_at updated_at",
    ),
    (
        "habit_completions",
        m.HabitCompletion,
        "id client_completion_id habit_id completed_on recorded_at",
    ),
    (
        "agenda",
        m.AgendaItem,
        "id client_agenda_item_id source_kind goal_task_id label_kind label_key title category "
        "goal_id estimated_duration_minutes scheduled_date "
        "start_time end_time time_zone position completed_at archived_at created_at updated_at",
    ),
    ("agenda_replanning", m.AgendaReplanApplication, "id client_application_id changes applied_at"),
    (
        "focus_sessions",
        m.FocusSession,
        "id client_focus_id intention_id category category_taxonomy_version "
        "planned_duration_seconds started_at ended_at goal_task_id agenda_item_id "
        "timing_version outcome",
    ),
    (
        "focus_events",
        m.FocusEvent,
        "id focus_session_id client_event_id sequence action phase_after occurred_at received_at",
    ),
    (
        "usage_metrics",
        m.UsageMetric,
        "id client_metric_id intention_id focus_session_id guiding_intention_id context_type "
        "declared_category observed_category category_taxonomy_version window_start window_end "
        "window_duration_seconds observed_duration_seconds coverage_complete "
        "planned_duration_seconds "
        "opening_count strategy_name strategy_version divergence_detected detection_score "
        "detection_reason feature_version feature_snapshot feature_exclusion_reason created_at",
    ),
    (
        "interventions",
        m.Intervention,
        "id intention_id usage_metric_id strategy_name strategy_version score reason_code "
        "message explanation status generated_at responded_at postponed_until",
    ),
    (
        "intervention_responses",
        m.InterventionResponseEvent,
        "id intervention_id client_response_id action responded_at postponed_until",
    ),
    (
        "acceptance_shadow",
        m.AcceptanceShadow,
        "intervention_id context_type evidence_version feature_version taxonomy_version "
        "usage_notice_version training_notice_version captured_at evidence "
        "probability model_version predicted_at",
    ),
    ("feedback", m.InterventionFeedback, "id intervention_id rating false_positive created_at"),
    (
        "preferences",
        m.InterventionPreference,
        "max_per_24_hours paused_until quiet_start quiet_end time_zone suggestions_enabled "
        "intention_deviation_enabled support_style notifications_enabled "
        "recreational_daily_limit_seconds rest_start rest_end rest_minimum_usage_seconds "
        "general_rules_valid_from updated_at",
    ),
    (
        "consent_events",
        m.ConsentEvent,
        "id client_event_id consent_type action notice_version occurred_at",
    ),
    (
        "personal_messages",
        m.PersonalMessage,
        "id client_message_id content triggers_mask active goal_id intention_id "
        "created_at updated_at",
    ),
    ("progress_events", m.ProgressEvent, "id goal_id task_id is_completed occurred_at"),
    (
        "exercise_executions",
        m.ExerciseExecution,
        "id exercise_id started_at status intervention_id focus_session_id "
        "client_finish_id ended_at effective_seconds result",
    ),
    ("wellbeing_check_ins", m.WellbeingCheckIn, "id recorded_at time_zone mood energy"),
)


async def export_profile(db: AsyncSession, profile_id: UUID, session_id: UUID) -> ProfileExport:
    # Auth has already read in this session. End that read-only transaction before
    # establishing the consistent snapshot; this GET has made no writes.
    await db.rollback()
    if db.bind is not None and db.bind.dialect.name == "postgresql":
        await db.connection(execution_options={"isolation_level": "REPEATABLE READ"})
        await db.execute(text("SET TRANSACTION READ ONLY"))
    await require_active_session(db, profile_id, session_id)
    profile = await db.scalar(
        select(m.AnonymousProfile)
        .where(m.AnonymousProfile.id == profile_id)
        .execution_options(populate_existing=True)
    )
    if profile is None:
        raise NotFoundError("Profile")
    data: dict[str, list[dict[str, Any]]] = {
        "profile": [
            {
                "id": profile.id,
                "display_name": profile.display_name,
                "improvement_areas": profile.improvement_areas,
                "created_at": profile.created_at,
            }
        ]
    }
    for name, model, columns in COLLECTIONS:
        fields = columns.split()
        statement = (
            select(*(getattr(model, field) for field in fields))
            .where(model.profile_id == profile_id)
            .order_by(*model.__table__.primary_key.columns)
            .limit(50_001)
        )
        if model is m.AcceptanceShadow:
            statement = statement.where(
                shadow_notice_is_current(),
                m.AcceptanceShadow.oldest_window_end >= utc_now() - timedelta(days=90),
            )
        rows = (await db.execute(statement)).mappings().all()
        if len(rows) > 50_000:
            raise AppError(413, "export_too_large", "Export exceeds the supported snapshot size")
        data[name] = [dict(row) for row in rows]
        if name == "goals":
            for row in data[name]:
                mode = row.pop("timeframe_mode")
                deadline = row.pop("timeframe_date")
                row["timeframe"] = None if mode is None else {"mode": mode, "date": deadline}
        if name == "personal_messages":
            from app.domain.personal_messages import TRIGGER_BITS

            for row in data[name]:
                mask = row.pop("triggers_mask")
                row["triggers"] = [
                    trigger.value for trigger, bit in TRIGGER_BITS.items() if mask & bit
                ]
    return ProfileExport(
        generated_at=utc_now(),
        profile_id=profile_id,
        data=data,
        retention={
            "usage_metrics_days": 90,
            "completed_focus_days": 90,
            "finished_exercises_days": 90,
            "wellbeing_days": 90,
            "candidate_bundles_days": 30,
            "backups_maximum_days": 30,
            "deletion_receipts_days": 30,
            "local_texts": "Only this device can add its local text after explicit choice",
        },
    )
