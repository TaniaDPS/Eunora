"""Replace only the designated demo profile's history in one transaction."""

import asyncio
import hashlib
import json
import os
import sys
from datetime import UTC, datetime, time, timedelta
from uuid import UUID, uuid4, uuid5
from zoneinfo import ZoneInfo

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.db.base import Base, utc_now
from app.db.session import AsyncSessionFactory, engine
from app.domain.enums import (
    ConsentAction,
    ConsentType,
    DetectionContextType,
    FocusOutcome,
    GuidingIntentionArea,
    GuidingStatementKind,
    InterventionStatus,
    SuggestionFrequency,
)
from app.domain.habits import HabitFrequency, HabitLabelKind
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.models import (
    Account,
    AgendaItem,
    AnonymousProfile,
    ConsentEvent,
    ExerciseExecution,
    FocusEvent,
    FocusSession,
    Goal,
    GoalTask,
    GuidingIntention,
    Habit,
    HabitCompletion,
    Intervention,
    InterventionPreference,
    InterventionResponseEvent,
    ProgressEvent,
    UsageMetric,
    WellbeingCheckIn,
)
from app.schemas.accounts import EmailCredentials
from app.services.accounts import password_hash
from app.services.consents import current_notice_version
from scripts.local_database import require_local_database

DEMO_EMAIL = "demo@eunora.app"
DEMO_PASSWORD = os.environ.get("DEMO_ACCOUNT_PASSWORD", "")
DEMO_ZONE = ZoneInfo("America/Santiago")


async def seed_demo_account(
    db: AsyncSession, *, email: str = DEMO_EMAIL, now: datetime | None = None
) -> dict[str, str | int]:
    """Caller owns the transaction; existing account, profile and sessions survive."""
    require_local_database(
        settings.database_host,
        settings.database_port,
        settings.postgres_db,
        os.getenv("EUNORA_POSTGRES_CONTAINER", ""),
        os.getenv("DATABASE_URL", ""),
    )
    if settings.app_env not in {"test", "development"} or settings.database_host != "127.0.0.1":
        raise ValueError("Demo data requires an isolated local database")
    if settings.postgres_db not in {"eunora_refactor", "eunora_refactor_test", "bienestar_test"}:
        raise ValueError("Unexpected local database")
    if db.bind is None or db.bind.engine.url != engine.url:
        raise ValueError("Demo session must use the isolated runner database")
    email = EmailCredentials(email=email, password=DEMO_PASSWORD).email
    now = (now or utc_now()).astimezone(UTC)
    today = now.astimezone(DEMO_ZONE).date()
    first = today - timedelta(days=13)
    created = datetime.combine(first, time(), DEMO_ZONE).astimezone(UTC)
    account = await db.scalar(select(Account).where(Account.email == email))
    if account is None:
        profile = AnonymousProfile(id=uuid4(), created_at=created)
        db.add(profile)
        await db.flush()
        account = Account(profile_id=profile.id, email=email, password_hash="")
        db.add(account)
    else:
        existing_profile = await db.get(AnonymousProfile, account.profile_id)
        if existing_profile is None:
            raise ValueError("Demo account has no profile")
        profile = existing_profile
        # Reverse FK order also clears records added while trying the demo.
        # Never remove identities, sessions, or any other profile's records.
        for table in reversed(Base.metadata.sorted_tables):
            if "profile_id" in table.c and table.name not in {"accounts", "anonymous_sessions"}:
                await db.execute(delete(table).where(table.c.profile_id == profile.id))
    account.password_hash = password_hash(DEMO_PASSWORD)
    profile.created_at = created
    profile.improvement_areas = ["focus", "wellbeing", "rest"]

    def key(value: str) -> UUID:
        return uuid5(profile.id, value)

    def fingerprint(value: str) -> str:
        return hashlib.sha256(f"demo:{profile.id}:{value}".encode()).hexdigest()

    def instant(day_offset: int, hour: int, minute: int = 0) -> datetime:
        return min(
            datetime.combine(first + timedelta(days=day_offset), time(hour, minute), DEMO_ZONE),
            now.astimezone(DEMO_ZONE),
        ).astimezone(UTC)

    for purpose in ConsentType:
        db.add(
            ConsentEvent(
                id=key(f"consent:{purpose}"),
                client_event_id=key(f"consent-client:{purpose}"),
                profile_id=profile.id,
                consent_type=purpose,
                action=ConsentAction.ACKNOWLEDGED
                if purpose == ConsentType.PRIVACY_NOTICE
                else ConsentAction.GRANTED,
                notice_version=current_notice_version(purpose),
                occurred_at=created,
            )
        )
    db.add(
        InterventionPreference(
            profile_id=profile.id,
            support_style="reflective",
            time_zone=DEMO_ZONE.key,
            max_per_24_hours=4,
            suggestions_enabled=True,
            intention_deviation_enabled=True,
            notifications_enabled=False,
            quiet_start=time(22),
            quiet_end=time(8),
        )
    )
    guiding = GuidingIntention(
        id=key("guiding"),
        client_guiding_intention_id=key("guiding-client"),
        profile_id=profile.id,
        area=GuidingIntentionArea.ORGANIZATION_GOALS,
        statement_kind=GuidingStatementKind.PRESET,
        statement_key="demo.intention.constancy",
        suggestion_frequency=SuggestionFrequency.BALANCED,
        started_at=created,
        created_at=created,
    )
    db.add(guiding)
    for index, label in enumerate(["projects", "balance"]):
        db.add(
            Goal(
                id=key(f"goal:{index}"),
                client_goal_id=key(f"goal-client:{index}"),
                profile_id=profile.id,
                label_kind=HabitLabelKind.PRESET,
                label_key=f"demo.goal.{label}",
                creation_fingerprint=fingerprint(f"goal:{index}"),
                created_at=created,
            )
        )
    await db.flush()
    task_labels = ["outline", "prototype", "review", "pause", "walk", "balance"]
    completed_tasks = {0: instant(6, 12), 1: instant(10, 12), 3: instant(11, 12)}
    for index, label in enumerate(task_labels):
        db.add(
            GoalTask(
                id=key(f"task:{index}"),
                client_task_id=key(f"task-client:{index}"),
                profile_id=profile.id,
                goal_id=key(f"goal:{index // 3}"),
                position=index % 3,
                label_kind=HabitLabelKind.PRESET,
                label_key=f"demo.task.{label}",
                creation_fingerprint=fingerprint(f"task:{index}"),
                created_at=created,
                completed_at=completed_tasks.get(index),
            )
        )
    await db.flush()
    for index, at in completed_tasks.items():
        db.add(
            ProgressEvent(
                profile_id=profile.id,
                goal_id=key(f"goal:{index // 3}"),
                task_id=key(f"task:{index}"),
                is_completed=True,
                occurred_at=at,
            )
        )
    for index, label in enumerate(["pause", "read", "walk"]):
        habit = Habit(
            id=key(f"habit:{index}"),
            client_habit_id=key(f"habit-client:{index}"),
            profile_id=profile.id,
            goal_id=key(f"goal:{0 if index == 1 else 1}"),
            label_kind=HabitLabelKind.PRESET,
            label_key=f"demo.habit.{label}",
            creation_fingerprint=fingerprint(f"habit:{index}"),
            frequency_type=HabitFrequency.DAILY,
            weekdays_mask=0,
            time_zone=DEMO_ZONE.key,
            scheduled_time=time(8 + index),
            is_active=True,
            created_at=created,
        )
        db.add(habit)
    await db.flush()
    for index in range(3):
        for day in range(14 if index == 0 else 13):
            db.add(
                HabitCompletion(
                    id=key(f"habit-done:{index}:{day}"),
                    client_completion_id=key(f"habit-done-client:{index}:{day}"),
                    profile_id=profile.id,
                    habit_id=key(f"habit:{index}"),
                    completed_on=first + timedelta(days=day),
                    recorded_at=instant(day, 9 + index),
                )
            )
    for day in range(14):
        category = ["study", "work", "wellbeing"][day % 3]
        duration = (25 if day % 2 == 0 else 50) * 60
        rest = (5 if duration == 1500 else 10) * 60
        end = min(instant(day, 11), now - timedelta(minutes=5))
        start = end - timedelta(seconds=duration + rest)
        task_index = 3 if category == "wellbeing" else 0 if day <= 6 else 1 if day <= 10 else 2
        focus = FocusSession(
            id=key(f"focus:{day}"),
            client_focus_id=key(f"focus-client:{day}"),
            profile_id=profile.id,
            goal_task_id=key(f"task:{task_index}"),
            category=category,
            category_taxonomy_version=CURRENT_CATEGORY_TAXONOMY,
            planned_duration_seconds=duration,
            started_at=start,
            ended_at=end,
            timing_version="focus-v1",
            outcome=FocusOutcome.COMPLETED,
        )
        db.add(focus)
        await db.flush()
        rest_start = start + timedelta(seconds=duration // 2)
        for sequence, (action, phase, at) in enumerate(
            [
                ("start", "work", start),
                ("start_rest", "rest", rest_start),
                ("end_rest", "work", rest_start + timedelta(seconds=rest)),
                ("completed", "ended", end),
            ],
            1,
        ):
            db.add(
                FocusEvent(
                    id=key(f"focus-event:{day}:{sequence}"),
                    profile_id=profile.id,
                    focus_session_id=focus.id,
                    client_event_id=key(f"event-client:{day}:{sequence}"),
                    sequence=sequence,
                    action=action,
                    phase_after=phase,
                    occurred_at=at,
                    received_at=at,
                    payload_fingerprint=fingerprint(f"focus-event:{day}:{sequence}"),
                )
            )
        db.add(
            ExerciseExecution(
                id=key(f"pause:{day}"),
                profile_id=profile.id,
                exercise_id="breathing",
                focus_session_id=focus.id,
                started_at=rest_start,
                ended_at=rest_start + timedelta(seconds=120),
                effective_seconds=120,
                client_finish_id=key(f"pause-finish:{day}"),
                status="completed",
            )
        )
        divergent = day in {3, 8, 11}
        for aligned in [True, False]:
            metric = UsageMetric(
                id=key(f"metric:{day}:{aligned}"),
                client_metric_id=key(f"metric-client:{day}:{aligned}"),
                profile_id=profile.id,
                focus_session_id=focus.id,
                guiding_intention_id=guiding.id,
                context_type=DetectionContextType.FOCUS_SESSION,
                declared_category=category,
                observed_category=category if aligned else "social",
                category_taxonomy_version=CURRENT_CATEGORY_TAXONOMY,
                window_start=start,
                window_end=start + timedelta(minutes=10),
                window_duration_seconds=600,
                observed_duration_seconds=(180 if aligned else 420)
                if divergent
                else (540 if aligned else 60),
                coverage_complete=True,
                planned_duration_seconds=duration,
                opening_count=2 if aligned else 4,
                payload_fingerprint=fingerprint(f"metric:{day}:{aligned}"),
                strategy_name="rules",
                strategy_version=settings.detection_strategy_version,
                divergence_detected=divergent and not aligned,
                detection_score=0.8 if divergent and not aligned else 0.05,
                detection_reason="category_mismatch" if divergent and not aligned else "aligned",
                created_at=start + timedelta(minutes=10),
            )
            db.add(metric)
            await db.flush()
            if divergent and not aligned:
                status = {
                    3: InterventionStatus.ACCEPTED,
                    8: InterventionStatus.DISMISSED,
                    11: InterventionStatus.INTENTIONAL_USE,
                }[day]
                at = start + timedelta(minutes=10)
                intervention = Intervention(
                    id=key(f"intervention:{day}"),
                    profile_id=profile.id,
                    usage_metric_id=metric.id,
                    strategy_name="rules",
                    strategy_version=settings.detection_strategy_version,
                    score=0.8,
                    reason_code="category_mismatch",
                    message=(
                        "Puedes volver a tu intención con un paso pequeño. ¿Qué necesitas ahora?"
                    ),
                    explanation=(
                        "Durante tu sesión de foco hubo más tiempo en redes "
                        "que en la actividad elegida."
                    ),
                    status=status,
                    generated_at=at,
                    responded_at=at + timedelta(minutes=1),
                )
                db.add(intervention)
                await db.flush()
                db.add(
                    InterventionResponseEvent(
                        profile_id=profile.id,
                        intervention_id=intervention.id,
                        client_response_id=key(f"intervention-response:{day}"),
                        action=status,
                        responded_at=intervention.responded_at,
                    )
                )
        db.add(
            AgendaItem(
                id=key(f"agenda-history:{day}"),
                client_agenda_item_id=key(f"agenda-history-client:{day}"),
                profile_id=profile.id,
                source_kind="personal_activity",
                label_kind="preset",
                label_key="demo.agenda.read",
                scheduled_date=first + timedelta(days=day),
                start_time=time(9),
                end_time=time(9, 25),
                time_zone=DEMO_ZONE.key,
                position=0,
                completed_at=end,
                creation_fingerprint=fingerprint(f"agenda:{day}"),
                created_at=created,
            )
        )
    for index, task_index in enumerate([2, 4]):
        db.add(
            AgendaItem(
                id=key(f"agenda-today:{index}"),
                client_agenda_item_id=key(f"agenda-today-client:{index}"),
                profile_id=profile.id,
                source_kind="goal_task",
                goal_task_id=key(f"task:{task_index}"),
                scheduled_date=today,
                start_time=time(14 + index * 3),
                end_time=time(14 + index * 3, 25),
                time_zone=DEMO_ZONE.key,
                position=index + 1,
                creation_fingerprint=fingerprint(f"agenda-today:{index}"),
                created_at=created,
            )
        )
    db.add(
        AgendaItem(
            id=key("agenda-flexible"),
            client_agenda_item_id=key("agenda-flexible-client"),
            profile_id=profile.id,
            source_kind="personal_activity",
            label_kind="preset",
            label_key="demo.agenda.walk",
            scheduled_date=today,
            time_zone=DEMO_ZONE.key,
            position=3,
            creation_fingerprint=fingerprint("agenda-flexible"),
            created_at=created,
        )
    )
    for day in range(7, 14):
        db.add(
            WellbeingCheckIn(
                id=key(f"wellbeing:{day}"),
                profile_id=profile.id,
                recorded_at=instant(day, 12),
                time_zone=DEMO_ZONE.key,
                mood=[4, 4, 5, 4, 5, 5, 4][day - 7],
                energy=[3, 3, 4, 3, 4, 4, 3][day - 7],
            )
        )
    await db.flush()
    return {
        "email": email,
        "profile_id": str(profile.id),
        "focus_sessions": 14,
        "habits": 3,
        "habit_completions": 40,
        "goals": 2,
        "agenda_items": 17,
        "wellbeing_check_ins": 7,
        "usage_metrics": 28,
        "interventions": 3,
    }


async def run() -> None:
    try:
        async with AsyncSessionFactory.begin() as db:
            result = await seed_demo_account(db, email=os.getenv("DEMO_ACCOUNT_EMAIL", DEMO_EMAIL))
        print(json.dumps(result))
    finally:
        await engine.dispose()


if __name__ == "__main__":
    try:
        if sys.platform == "win32":
            asyncio.set_event_loop_policy(asyncio.WindowsSelectorEventLoopPolicy())
        asyncio.run(run())
    except Exception:
        # Connection errors can contain credentials; never log the URL or parameters.
        print("Demo seed failed; the transaction was rolled back. Check database configuration.")
        raise SystemExit(1) from None
