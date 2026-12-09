"""Enrich only the explicitly identified local showcase, preserving existing rows.

Run inside eunora-local-api-1. Never use this against a deployed database.
"""

import asyncio
import hashlib
from datetime import UTC, datetime, time, timedelta
from uuid import UUID, uuid5
from zoneinfo import ZoneInfo

from sqlalchemy import select

from app.core.config import settings
from app.db.session import AsyncSessionFactory, engine
from app.domain.enums import ConsentType, DetectionContextType, FocusOutcome, InterventionStatus
from app.domain.requested_interventions import PRESET_MESSAGES
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.models import (
    Account,
    AnonymousProfile,
    ConsentEvent,
    ExerciseExecution,
    FocusEvent,
    FocusSession,
    Goal,
    GuidingIntention,
    Habit,
    Intervention,
    InterventionResponseEvent,
    UsageMetric,
    WellbeingCheckIn,
)
from app.models.personal_messages import PersonalMessage

PROFILE = UUID("8755bee6-9756-44cd-be19-ab8ecc16a3a4")
ZONE = ZoneInfo("America/Santiago")


async def main():
    assert settings.app_env == "development"
    assert settings.database_host == "db" and settings.postgres_db == "eunora_local"
    async with AsyncSessionFactory.begin() as db:
        account = await db.scalar(select(Account).where(Account.profile_id == PROFILE))
        assert account and account.email == "demo@eunora.app"
        now = datetime.now(UTC)
        today = now.astimezone(ZONE).date()
        first = today - timedelta(days=27)

        def key(s):
            return uuid5(PROFILE, "showcase-v2:" + s)

        def fp(s):
            return hashlib.sha256(str(key(s)).encode()).hexdigest()

        def at(day, hour=0, minute=0):
            return datetime.combine(
                first + timedelta(days=day), time(hour, minute), ZONE
            ).astimezone(UTC)

        async def rows(cls):
            return list((await db.scalars(select(cls).where(cls.profile_id == PROFILE))).all())

        async def upsert(cls, ident, **values):
            obj = await db.get(cls, ident)
            if obj is None:
                obj = cls(**values)
                db.add(obj)
            else:
                for k, v in values.items():
                    setattr(obj, k, v)
            return obj

        profile = await db.get(AnonymousProfile, PROFILE)
        profile.display_name = "Demo"
        profile.created_at = at(0)
        for consent in await rows(ConsentEvent):
            consent.occurred_at = at(0)
            if consent.consent_type == ConsentType.USAGE_METRICS_PROCESSING:
                consent.notice_version = settings.usage_metrics_general_notice_version
        guiding = next(g for g in await rows(GuidingIntention) if g.ended_at is None)
        guiding.statement_key = "eunora.organization_goals.step_by_step.v1"
        guiding.started_at = at(0)
        for g in await rows(Goal):
            g.category = "wellbeing" if g.label_key == "demo.goal.balance" else "work"
            g.title = (
                "Cuidar mi energía y mi bienestar"
                if g.category == "wellbeing"
                else "Avanzar con constancia en mis proyectos"
            )
            g.timeframe_mode = "thisMonth"
        for h in await rows(Habit):
            h.category = "study" if h.label_key == "demo.habit.read" else "wellbeing"
        # Preserve existing usage identities (including intervention references),
        # but replace the old ten-minute samples with coherent daily windows.
        old_metrics = await rows(UsageMetric)
        for day in range(28):
            start, end = at(day), min(at(day + 1), now)
            low = day % 4 in (0, 1)
            minutes = {
                "social": (24 + day % 17) if low else (85 + day % 31),
                "video": 15 + (day * 7) % 40,
                "work": 30 + (day * 11) % 65,
                "study": 25 + (day * 13) % 70,
                "communication": 10 + day % 22,
            }
            existing = [
                m
                for m in old_metrics
                if m.window_start.astimezone(ZONE).date() == start.astimezone(ZONE).date()
            ]
            for category, mins in minutes.items():
                previous = next((m for m in existing if m.observed_category == category), None)
                ident = previous.id if previous else key(f"usage:{day}:{category}")
                await upsert(
                    UsageMetric,
                    ident,
                    id=ident,
                    profile_id=PROFILE,
                    client_metric_id=previous.client_metric_id
                    if previous
                    else key(f"usage-client:{day}:{category}"),
                    guiding_intention_id=guiding.id,
                    focus_session_id=None,
                    context_type=DetectionContextType.GENERAL_USAGE_V1,
                    declared_category=None,
                    observed_category=category,
                    category_taxonomy_version=CURRENT_CATEGORY_TAXONOMY,
                    window_start=start,
                    window_end=end,
                    window_duration_seconds=int((end - start).total_seconds()),
                    observed_duration_seconds=mins * 60,
                    coverage_complete=True,
                    opening_count=3 + day % 12,
                    payload_fingerprint=fp(f"usage:{day}:{category}"),
                    strategy_name="rules",
                    strategy_version=settings.detection_strategy_version,
                    divergence_detected=False,
                    detection_score=0.0,
                    detection_reason="aligned",
                    created_at=end,
                )
            # Old categories outside this set get the same observation window.
            for m in existing:
                if m.observed_category not in minutes:
                    m.window_start, m.window_end = start, end
                    m.window_duration_seconds = int((end - start).total_seconds())
                    m.focus_session_id = None
                    m.context_type = DetectionContextType.GENERAL_USAGE_V1
            check = next(
                (
                    w
                    for w in await rows(WellbeingCheckIn)
                    if w.recorded_at.astimezone(ZONE).date() == start.astimezone(ZONE).date()
                ),
                None,
            )
            ident = check.id if check else key(f"wellbeing:{day}")
            await upsert(
                WellbeingCheckIn,
                (ident, PROFILE),
                id=ident,
                profile_id=PROFILE,
                recorded_at=min(at(day, 12), now),
                time_zone=ZONE.key,
                mood=(4 + day % 2) if low else (2 + day % 2),
                energy=2 + day % 4,
            )
            # Add a distinct earlier history, so period comparisons have evidence.
            if day < 14:
                duration = [20, 35, 45, 25, 50, 30, 40][day % 7] * 60
                start_focus = at(day, [9, 10, 16, 10, 9, 11, 10][day % 7])
                ident = key(f"focus:{day}")
                await upsert(
                    FocusSession,
                    ident,
                    id=ident,
                    profile_id=PROFILE,
                    client_focus_id=key(f"focus-client:{day}"),
                    category="study",
                    category_taxonomy_version=CURRENT_CATEGORY_TAXONOMY,
                    planned_duration_seconds=duration,
                    started_at=start_focus,
                    ended_at=start_focus + timedelta(seconds=duration),
                    timing_version="focus-v1",
                    outcome=FocusOutcome.COMPLETED,
                )
                await db.flush()
                for seq, action, phase, stamp in [
                    (1, "start", "work", start_focus),
                    (2, "completed", "ended", start_focus + timedelta(seconds=duration)),
                ]:
                    eid = key(f"event:{day}:{seq}")
                    await upsert(
                        FocusEvent,
                        eid,
                        id=eid,
                        profile_id=PROFILE,
                        focus_session_id=ident,
                        client_event_id=key(f"event-client:{day}:{seq}"),
                        sequence=seq,
                        action=action,
                        phase_after=phase,
                        occurred_at=stamp,
                        received_at=stamp,
                        payload_fingerprint=fp(f"event:{day}:{seq}"),
                    )
        await db.flush()
        # Vary the original fortnight too; keep timing events consistent.
        for i in range(14):
            focus = await db.get(FocusSession, uuid5(PROFILE, f"focus:{i}"))
            if focus is None:
                continue
            seconds = [25, 40, 30, 55, 35, 45, 20][i % 7] * 60 + (300 if i >= 7 else 0)
            focus.planned_duration_seconds = seconds
            focus.started_at = at(i + 14, [9, 10, 15, 10, 11, 9, 10][i % 7])
            focus.ended_at = focus.started_at + timedelta(seconds=seconds + 300)
            stamps = [
                focus.started_at,
                focus.started_at + timedelta(seconds=seconds // 2),
                focus.started_at + timedelta(seconds=seconds // 2 + 300),
                focus.ended_at,
            ]
            for event in (
                await db.scalars(
                    select(FocusEvent).where(
                        FocusEvent.profile_id == PROFILE, FocusEvent.focus_session_id == focus.id
                    )
                )
            ).all():
                event.occurred_at = event.received_at = stamps[event.sequence - 1]
        exercises = [
            ("breathing", 120),
            ("meditation", 300),
            ("stretch", 180),
            ("walk", 600),
            ("screenBreak", 300),
            ("sensory", 180),
        ]
        pauses = sorted(await rows(ExerciseExecution), key=lambda p: p.started_at)
        for i, p in enumerate(pauses):
            exercise, seconds = exercises[i % len(exercises)]
            p.exercise_id, p.effective_seconds = exercise, seconds
            p.ended_at = min(p.started_at + timedelta(seconds=seconds), now)
        # Keep old suggestions, vary their copy and add current-week examples.
        messages = [PRESET_MESSAGES[k] for k in PRESET_MESSAGES if "organization_goals" in k]
        for i, intervention in enumerate(await rows(Intervention)):
            intervention.message = messages[i % 3]
        for i, day in enumerate([26, 27]):
            metric = await db.get(UsageMetric, key(f"usage:{day}:communication"))
            ident = key(f"intervention:{day}")
            stamp = at(day, 10, 15)
            await upsert(
                Intervention,
                ident,
                id=ident,
                profile_id=PROFILE,
                usage_metric_id=metric.id,
                strategy_name="rules",
                strategy_version=settings.detection_strategy_version,
                score=0.8,
                reason_code="category_mismatch",
                message=messages[i],
                explanation="Ejemplo ficticio de sugerencia durante una sesión de trabajo.",
                status=InterventionStatus.ACCEPTED,
                generated_at=stamp,
                responded_at=stamp + timedelta(minutes=1),
            )
            await db.flush()
            rid = key(f"response:{day}")
            await upsert(
                InterventionResponseEvent,
                rid,
                id=rid,
                profile_id=PROFILE,
                intervention_id=ident,
                client_response_id=key(f"response-client:{day}"),
                action=InterventionStatus.ACCEPTED,
                responded_at=stamp + timedelta(minutes=1),
            )
            pid = key(f"linked-pause:{day}")
            await upsert(
                ExerciseExecution,
                (pid, PROFILE),
                id=pid,
                profile_id=PROFILE,
                exercise_id="breathing" if i == 0 else "screenBreak",
                intervention_id=ident,
                started_at=stamp + timedelta(minutes=1),
                ended_at=stamp + timedelta(minutes=4),
                effective_seconds=180,
                client_finish_id=key(f"pause-finish:{day}"),
                status="completed",
            )
        for i, content in enumerate(
            [
                "Un paso pequeño también cuenta.",
                "Puedo avanzar sin hacerlo todo hoy.",
                "Descansar también es cuidar mi proyecto.",
                "Vuelvo a mi ritmo, con paciencia.",
            ]
        ):
            ident = key(f"message:{i}")
            await upsert(
                PersonalMessage,
                ident,
                id=ident,
                profile_id=PROFILE,
                client_message_id=key(f"message-client:{i}"),
                content=content,
                triggers_mask=7,
                active=True,
                intention_id=guiding.id,
            )
        await db.flush()
        print(
            "Updated only demo@eunora.app: name, valid intention, 28 days, varied usage/pauses, "
            "current suggestions and 4 messages."
        )
    await engine.dispose()


if __name__ == "__main__":
    asyncio.run(main())
