from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import pytest
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.domain.enums import (
    DetectionContextType,
    FeedbackRating,
    FocusOutcome,
    InterventionStatus,
)
from app.models import (
    AnonymousProfile,
    FocusSession,
    Intervention,
    InterventionFeedback,
    InterventionResponseEvent,
    UsageMetric,
)
from app.services.summaries import build_weekly_summary

pytestmark = pytest.mark.integration

TAXONOMY_VERSION = "categories-provisional-v1"
PERIOD_END = datetime(2026, 9, 12, 12, 0, tzinfo=UTC)
PERIOD_START = PERIOD_END - timedelta(days=7)


async def _create_profile(session: AsyncSession) -> AnonymousProfile:
    profile = AnonymousProfile()
    session.add(profile)
    await session.flush()
    return profile


def _usage_metric(
    *,
    profile_id: UUID,
    window_end: datetime,
    observed_duration_seconds: int,
) -> UsageMetric:
    window_duration_seconds = max(observed_duration_seconds, 60)

    return UsageMetric(
        client_metric_id=uuid4(),
        profile_id=profile_id,
        intention_id=None,
        focus_session_id=None,
        context_type=DetectionContextType.NONE,
        declared_category=None,
        observed_category="social",
        category_taxonomy_version=TAXONOMY_VERSION,
        window_start=window_end - timedelta(seconds=window_duration_seconds),
        window_end=window_end,
        window_duration_seconds=window_duration_seconds,
        observed_duration_seconds=observed_duration_seconds,
        planned_duration_seconds=None,
        opening_count=0,
        payload_fingerprint=uuid4().hex * 2,
        strategy_name="rules",
        strategy_version="rules-v1.1",
        divergence_detected=False,
        detection_score=0.0,
        detection_reason="integration_test",
    )


async def _create_intervention(
    session: AsyncSession,
    *,
    profile_id: UUID,
    generated_at: datetime,
    metric_window_end: datetime | None = None,
    observed_duration_seconds: int = 1,
    status: InterventionStatus = InterventionStatus.PENDING,
) -> Intervention:
    metric = _usage_metric(
        profile_id=profile_id,
        window_end=metric_window_end or generated_at,
        observed_duration_seconds=observed_duration_seconds,
    )
    session.add(metric)
    await session.flush()

    intervention = Intervention(
        profile_id=profile_id,
        intention_id=None,
        usage_metric_id=metric.id,
        strategy_name="rules",
        strategy_version="rules-v1.1",
        score=0.5,
        reason_code="integration_test",
        message="Integration test intervention",
        explanation="Created for weekly summary integration testing.",
        status=status,
        generated_at=generated_at,
    )
    session.add(intervention)
    await session.flush()

    return intervention


def _focus_session(
    *,
    profile_id: UUID,
    started_at: datetime,
    ended_at: datetime | None,
    outcome: FocusOutcome,
) -> FocusSession:
    return FocusSession(
        profile_id=profile_id,
        intention_id=None,
        category="study",
        category_taxonomy_version=TAXONOMY_VERSION,
        planned_duration_seconds=3_600,
        started_at=started_at,
        ended_at=ended_at,
        outcome=outcome,
    )


async def test_weekly_summary_returns_zero_for_empty_profile(
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    async with session_factory() as session:
        profile = await _create_profile(session)
        await session.commit()

        result = await build_weekly_summary(
            session,
            profile.id,
            period_end=PERIOD_END,
        )

    assert result.period_start == PERIOD_START
    assert result.period_end == PERIOD_END
    assert result.observed_usage_seconds == 0
    assert result.focus_sessions_started == 0
    assert result.focus_sessions_completed == 0
    assert result.interventions_generated == 0
    assert result.interventions_accepted == 0
    assert result.intentional_use_responses == 0
    assert result.feedback_false_positives == 0


async def test_weekly_summary_respects_exact_time_boundaries(
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    timestamps_and_usage = [
        (PERIOD_START, 10),
        (PERIOD_START + timedelta(microseconds=1), 20),
        (PERIOD_END - timedelta(microseconds=1), 30),
        (PERIOD_END, 40),
        (PERIOD_START - timedelta(microseconds=1), 50),
    ]

    async with session_factory() as session:
        profile = await _create_profile(session)

        for timestamp, observed_seconds in timestamps_and_usage:
            intervention = await _create_intervention(
                session,
                profile_id=profile.id,
                generated_at=timestamp,
                metric_window_end=timestamp,
                observed_duration_seconds=observed_seconds,
            )
            session.add(
                InterventionFeedback(
                    profile_id=profile.id,
                    intervention_id=intervention.id,
                    rating=FeedbackRating.INCORRECT,
                    false_positive=True,
                    created_at=timestamp,
                )
            )

        await session.commit()

        result = await build_weekly_summary(
            session,
            profile.id,
            period_end=PERIOD_END,
        )

    assert result.observed_usage_seconds == 60
    assert result.interventions_generated == 3
    assert result.feedback_false_positives == 3

    assert result.focus_sessions_started == 0
    assert result.focus_sessions_completed == 0
    assert result.interventions_accepted == 0
    assert result.intentional_use_responses == 0


async def test_weekly_summary_counts_focus_sessions_by_correct_dates(
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    async with session_factory() as session:
        profile = await _create_profile(session)

        sessions = [
            # Iniciada y completada dentro: cuenta en ambos contadores.
            _focus_session(
                profile_id=profile.id,
                started_at=PERIOD_START + timedelta(hours=1),
                ended_at=PERIOD_START + timedelta(hours=2),
                outcome=FocusOutcome.COMPLETED,
            ),
            # Iniciada antes y completada dentro: solo cuenta como completada.
            _focus_session(
                profile_id=profile.id,
                started_at=PERIOD_START - timedelta(hours=2),
                ended_at=PERIOD_START + timedelta(hours=3),
                outcome=FocusOutcome.COMPLETED,
            ),
            # Iniciada dentro y completada fuera: solo cuenta como iniciada.
            _focus_session(
                profile_id=profile.id,
                started_at=PERIOD_START + timedelta(hours=4),
                ended_at=PERIOD_END + timedelta(hours=1),
                outcome=FocusOutcome.COMPLETED,
            ),
            # Completada exactamente en period_start: debe incluirse.
            _focus_session(
                profile_id=profile.id,
                started_at=PERIOD_START - timedelta(hours=3),
                ended_at=PERIOD_START,
                outcome=FocusOutcome.COMPLETED,
            ),
            # Completada exactamente en period_end: debe excluirse.
            _focus_session(
                profile_id=profile.id,
                started_at=PERIOD_START - timedelta(hours=4),
                ended_at=PERIOD_END,
                outcome=FocusOutcome.COMPLETED,
            ),
            # Activa y sin ended_at: solo cuenta como iniciada.
            _focus_session(
                profile_id=profile.id,
                started_at=PERIOD_START + timedelta(hours=5),
                ended_at=None,
                outcome=FocusOutcome.ACTIVE,
            ),
        ]

        session.add_all(sessions)
        await session.commit()

        result = await build_weekly_summary(
            session,
            profile.id,
            period_end=PERIOD_END,
        )

    assert result.focus_sessions_started == 3
    assert result.focus_sessions_completed == 3


async def test_weekly_summary_counts_response_events_by_responded_at(
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    async with session_factory() as session:
        profile = await _create_profile(session)

        # Generada antes, aceptada dentro y con estado actual distinto.
        accepted_intervention = await _create_intervention(
            session,
            profile_id=profile.id,
            generated_at=PERIOD_START - timedelta(days=1),
            metric_window_end=PERIOD_START - timedelta(days=1),
            status=InterventionStatus.REJECTED,
        )
        session.add(
            InterventionResponseEvent(
                profile_id=profile.id,
                intervention_id=accepted_intervention.id,
                client_response_id=uuid4(),
                action=InterventionStatus.ACCEPTED,
                responded_at=PERIOD_START + timedelta(hours=1),
            )
        )

        # Generada dentro, pero aceptada fuera del periodo.
        outside_response_intervention = await _create_intervention(
            session,
            profile_id=profile.id,
            generated_at=PERIOD_START + timedelta(hours=2),
            metric_window_end=PERIOD_START - timedelta(days=1),
            status=InterventionStatus.ACCEPTED,
        )
        session.add(
            InterventionResponseEvent(
                profile_id=profile.id,
                intervention_id=outside_response_intervention.id,
                client_response_id=uuid4(),
                action=InterventionStatus.ACCEPTED,
                responded_at=PERIOD_END,
            )
        )

        # Respuesta de uso intencional dentro del periodo.
        intentional_intervention = await _create_intervention(
            session,
            profile_id=profile.id,
            generated_at=PERIOD_START - timedelta(days=2),
            metric_window_end=PERIOD_START - timedelta(days=2),
            status=InterventionStatus.DISMISSED,
        )
        session.add(
            InterventionResponseEvent(
                profile_id=profile.id,
                intervention_id=intentional_intervention.id,
                client_response_id=uuid4(),
                action=InterventionStatus.INTENTIONAL_USE,
                responded_at=PERIOD_START + timedelta(hours=3),
            )
        )

        # Una posposición no aumenta ninguno de los dos contadores.
        postponed_intervention = await _create_intervention(
            session,
            profile_id=profile.id,
            generated_at=PERIOD_START - timedelta(days=3),
            metric_window_end=PERIOD_START - timedelta(days=3),
            status=InterventionStatus.POSTPONED,
        )
        postponed_at = PERIOD_START + timedelta(hours=4)
        session.add(
            InterventionResponseEvent(
                profile_id=profile.id,
                intervention_id=postponed_intervention.id,
                client_response_id=uuid4(),
                action=InterventionStatus.POSTPONED,
                responded_at=postponed_at,
                postponed_until=postponed_at + timedelta(hours=1),
            )
        )

        await session.commit()

        result = await build_weekly_summary(
            session,
            profile.id,
            period_end=PERIOD_END,
        )

    assert result.interventions_generated == 1
    assert result.interventions_accepted == 1
    assert result.intentional_use_responses == 1


async def test_weekly_summary_isolates_data_between_profiles(
    session_factory: async_sessionmaker[AsyncSession],
) -> None:
    event_time = PERIOD_START + timedelta(hours=6)

    async with session_factory() as session:
        first_profile = await _create_profile(session)
        second_profile = await _create_profile(session)

        first_intervention = await _create_intervention(
            session,
            profile_id=first_profile.id,
            generated_at=event_time,
            metric_window_end=event_time,
            observed_duration_seconds=11,
            status=InterventionStatus.ACCEPTED,
        )
        second_intervention = await _create_intervention(
            session,
            profile_id=second_profile.id,
            generated_at=event_time,
            metric_window_end=event_time,
            observed_duration_seconds=22,
            status=InterventionStatus.ACCEPTED,
        )

        session.add_all(
            [
                _focus_session(
                    profile_id=first_profile.id,
                    started_at=event_time,
                    ended_at=event_time + timedelta(minutes=30),
                    outcome=FocusOutcome.COMPLETED,
                ),
                _focus_session(
                    profile_id=second_profile.id,
                    started_at=event_time,
                    ended_at=event_time + timedelta(minutes=30),
                    outcome=FocusOutcome.COMPLETED,
                ),
                InterventionResponseEvent(
                    profile_id=first_profile.id,
                    intervention_id=first_intervention.id,
                    client_response_id=uuid4(),
                    action=InterventionStatus.ACCEPTED,
                    responded_at=event_time,
                ),
                InterventionResponseEvent(
                    profile_id=second_profile.id,
                    intervention_id=second_intervention.id,
                    client_response_id=uuid4(),
                    action=InterventionStatus.ACCEPTED,
                    responded_at=event_time,
                ),
            ]
        )

        await session.commit()

        first_result = await build_weekly_summary(
            session,
            first_profile.id,
            period_end=PERIOD_END,
        )
        second_result = await build_weekly_summary(
            session,
            second_profile.id,
            period_end=PERIOD_END,
        )

    assert first_result.observed_usage_seconds == 11
    assert second_result.observed_usage_seconds == 22

    assert first_result.focus_sessions_started == 1
    assert second_result.focus_sessions_started == 1

    assert first_result.focus_sessions_completed == 1
    assert second_result.focus_sessions_completed == 1

    assert first_result.interventions_generated == 1
    assert second_result.interventions_generated == 1

    assert first_result.interventions_accepted == 1
    assert second_result.interventions_accepted == 1

    assert first_result.intentional_use_responses == 0
    assert second_result.intentional_use_responses == 0
