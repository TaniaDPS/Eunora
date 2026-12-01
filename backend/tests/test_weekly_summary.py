from datetime import UTC, datetime, timedelta
from unittest.mock import AsyncMock, Mock
from uuid import UUID, uuid4

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy.sql import operators, visitors
from sqlalchemy.sql.elements import BinaryExpression
from sqlalchemy.sql.selectable import Select

from app.api.dependencies import get_current_profile
from app.api.routes.summaries import router
from app.core.errors import AppError, app_error_handler
from app.db.session import get_db
from app.domain.enums import FocusOutcome, InterventionStatus
from app.models import (
    AnonymousProfile,
    FocusSession,
    InterventionResponseEvent,
)
from app.services.summaries import WeeklySummaryData, build_weekly_summary

FIXED_PERIOD_END = datetime(2026, 9, 12, 12, 0, tzinfo=UTC)
FIXED_PERIOD_START = FIXED_PERIOD_END - timedelta(days=7)


def _aggregate_result(*values: int) -> Mock:
    result = Mock()
    result.one.return_value = values
    return result


def _summary_db(
    *,
    observed_usage_seconds: int = 0,
    focus_sessions_started: int = 0,
    focus_sessions_completed: int = 0,
    interventions_generated: int = 0,
    interventions_accepted: int = 0,
    intentional_use_responses: int = 0,
    feedback_false_positives: int = 0,
) -> AsyncMock:
    db = AsyncMock()

    db.scalar.side_effect = [
        observed_usage_seconds,
        interventions_generated,
        feedback_false_positives,
    ]

    db.execute.side_effect = [
        _aggregate_result(
            focus_sessions_started,
            focus_sessions_completed,
        ),
        _aggregate_result(
            interventions_accepted,
            intentional_use_responses,
        ),
    ]

    return db


def _captured_statements(db: AsyncMock) -> list[Select]:
    return [
        *(call.args[0] for call in db.scalar.await_args_list),
        *(call.args[0] for call in db.execute.await_args_list),
    ]


def _binary_expressions(clause) -> list[BinaryExpression]:
    return [
        element for element in visitors.iterate(clause) if isinstance(element, BinaryExpression)
    ]


def _has_column_comparison(
    clause,
    column,
    expected_operator,
    expected_value,
) -> bool:
    target_column = column.__clause_element__()

    return any(
        expression.operator is expected_operator
        and expression.left.compare(target_column)
        and getattr(expression.right, "value", object()) == expected_value
        for expression in _binary_expressions(clause)
    )


def _uses_column(clause, column) -> bool:
    target_column = column.__clause_element__()

    return any(expression.left.compare(target_column) for expression in _binary_expressions(clause))


def _has_owner_filter(statement: Select, profile_id: UUID) -> bool:
    return any(
        expression.operator is operators.eq
        and getattr(expression.left, "key", None) == "profile_id"
        and getattr(expression.right, "value", None) == profile_id
        for expression in _binary_expressions(statement)
    )


def _has_period_bound(statement: Select, expected_operator, expected_value) -> bool:
    return any(
        expression.operator is expected_operator
        and getattr(expression.right, "value", object()) == expected_value
        for expression in _binary_expressions(statement)
    )


def _focus_statement(db: AsyncMock) -> Select:
    return db.execute.await_args_list[0].args[0]


def _response_statement(db: AsyncMock) -> Select:
    return db.execute.await_args_list[1].args[0]


@pytest.mark.asyncio
async def test_weekly_summary_returns_internal_data_with_fixed_period_end() -> None:
    db = _summary_db()
    profile_id = uuid4()

    result = await build_weekly_summary(
        db,
        profile_id,
        period_end=FIXED_PERIOD_END,
    )

    assert isinstance(result, WeeklySummaryData)
    assert result.period_end == FIXED_PERIOD_END
    assert result.period_start == FIXED_PERIOD_START


@pytest.mark.asyncio
async def test_weekly_summary_normalizes_period_end_to_utc() -> None:
    db = _summary_db()
    period_end = datetime.fromisoformat("2026-09-12T09:00:00-03:00")

    result = await build_weekly_summary(
        db,
        uuid4(),
        period_end=period_end,
    )

    assert result.period_end == FIXED_PERIOD_END
    assert result.period_start == FIXED_PERIOD_START


@pytest.mark.asyncio
async def test_weekly_summary_rejects_naive_period_end() -> None:
    db = _summary_db()

    with pytest.raises(
        ValueError,
        match="period_end must include timezone information",
    ):
        await build_weekly_summary(
            db,
            uuid4(),
            period_end=datetime(2026, 9, 12, 12, 0),
        )

    db.scalar.assert_not_awaited()
    db.execute.assert_not_awaited()


@pytest.mark.asyncio
async def test_weekly_summary_assigns_counters_to_correct_fields() -> None:
    db = _summary_db(
        observed_usage_seconds=100,
        focus_sessions_started=2,
        focus_sessions_completed=3,
        interventions_generated=4,
        interventions_accepted=5,
        intentional_use_responses=6,
        feedback_false_positives=7,
    )

    result = await build_weekly_summary(
        db,
        uuid4(),
        period_end=FIXED_PERIOD_END,
    )

    assert result.observed_usage_seconds == 100
    assert result.focus_sessions_started == 2
    assert result.focus_sessions_completed == 3
    assert result.interventions_generated == 4
    assert result.interventions_accepted == 5
    assert result.intentional_use_responses == 6
    assert result.feedback_false_positives == 7


@pytest.mark.asyncio
async def test_weekly_summary_performs_at_most_five_queries() -> None:
    db = _summary_db()

    await build_weekly_summary(
        db,
        uuid4(),
        period_end=FIXED_PERIOD_END,
    )

    assert db.scalar.await_count == 3
    assert db.execute.await_count == 2
    assert db.scalar.await_count + db.execute.await_count <= 5


@pytest.mark.asyncio
async def test_weekly_summary_filters_every_query_by_owner() -> None:
    db = _summary_db()
    profile_id = uuid4()

    await build_weekly_summary(
        db,
        profile_id,
        period_end=FIXED_PERIOD_END,
    )

    statements = _captured_statements(db)

    assert len(statements) == 5

    for statement in statements:
        assert isinstance(statement, Select)
        assert _has_owner_filter(statement, profile_id)


@pytest.mark.asyncio
async def test_weekly_summary_uses_inclusive_start_and_exclusive_end() -> None:
    db = _summary_db()

    await build_weekly_summary(
        db,
        uuid4(),
        period_end=FIXED_PERIOD_END,
    )

    statements = _captured_statements(db)

    assert len(statements) == 5

    for statement in statements:
        assert _has_period_bound(
            statement,
            operators.ge,
            FIXED_PERIOD_START,
        )
        assert _has_period_bound(
            statement,
            operators.lt,
            FIXED_PERIOD_END,
        )


@pytest.mark.asyncio
async def test_focus_sessions_started_uses_started_at() -> None:
    db = _summary_db()

    await build_weekly_summary(
        db,
        uuid4(),
        period_end=FIXED_PERIOD_END,
    )

    statement = _focus_statement(db)
    started_aggregate = list(statement.selected_columns)[0]

    assert _has_column_comparison(
        started_aggregate,
        FocusSession.started_at,
        operators.ge,
        FIXED_PERIOD_START,
    )
    assert _has_column_comparison(
        started_aggregate,
        FocusSession.started_at,
        operators.lt,
        FIXED_PERIOD_END,
    )
    assert not _uses_column(
        started_aggregate,
        FocusSession.ended_at,
    )


@pytest.mark.asyncio
async def test_focus_sessions_completed_uses_ended_at() -> None:
    db = _summary_db()

    await build_weekly_summary(
        db,
        uuid4(),
        period_end=FIXED_PERIOD_END,
    )

    statement = _focus_statement(db)
    completed_aggregate = list(statement.selected_columns)[1]

    assert _has_column_comparison(
        completed_aggregate,
        FocusSession.ended_at,
        operators.ge,
        FIXED_PERIOD_START,
    )
    assert _has_column_comparison(
        completed_aggregate,
        FocusSession.ended_at,
        operators.lt,
        FIXED_PERIOD_END,
    )
    assert _has_column_comparison(
        completed_aggregate,
        FocusSession.outcome,
        operators.eq,
        FocusOutcome.COMPLETED,
    )
    assert not _uses_column(
        completed_aggregate,
        FocusSession.started_at,
    )


@pytest.mark.asyncio
async def test_intervention_responses_use_responded_at() -> None:
    db = _summary_db()

    await build_weekly_summary(
        db,
        uuid4(),
        period_end=FIXED_PERIOD_END,
    )

    statement = _response_statement(db)

    assert _has_column_comparison(
        statement,
        InterventionResponseEvent.responded_at,
        operators.ge,
        FIXED_PERIOD_START,
    )
    assert _has_column_comparison(
        statement,
        InterventionResponseEvent.responded_at,
        operators.lt,
        FIXED_PERIOD_END,
    )


@pytest.mark.asyncio
async def test_interventions_accepted_uses_accepted_action() -> None:
    db = _summary_db()

    await build_weekly_summary(
        db,
        uuid4(),
        period_end=FIXED_PERIOD_END,
    )

    statement = _response_statement(db)
    accepted_aggregate = list(statement.selected_columns)[0]

    assert _has_column_comparison(
        accepted_aggregate,
        InterventionResponseEvent.action,
        operators.eq,
        InterventionStatus.ACCEPTED,
    )
    assert not _has_column_comparison(
        accepted_aggregate,
        InterventionResponseEvent.action,
        operators.eq,
        InterventionStatus.INTENTIONAL_USE,
    )


@pytest.mark.asyncio
async def test_intentional_use_responses_uses_intentional_action() -> None:
    db = _summary_db()

    await build_weekly_summary(
        db,
        uuid4(),
        period_end=FIXED_PERIOD_END,
    )

    statement = _response_statement(db)
    intentional_aggregate = list(statement.selected_columns)[1]

    assert _has_column_comparison(
        intentional_aggregate,
        InterventionResponseEvent.action,
        operators.eq,
        InterventionStatus.INTENTIONAL_USE,
    )
    assert not _has_column_comparison(
        intentional_aggregate,
        InterventionResponseEvent.action,
        operators.eq,
        InterventionStatus.ACCEPTED,
    )


@pytest.mark.asyncio
async def test_weekly_summary_route_preserves_response_json() -> None:
    test_app = FastAPI()
    test_app.include_router(router, prefix="/api/v1")
    test_app.add_exception_handler(AppError, app_error_handler)

    profile_id = uuid4()
    profile = AnonymousProfile(id=profile_id)

    async def override_current_profile() -> AnonymousProfile:
        return profile

    async def override_get_db():
        yield _summary_db(
            observed_usage_seconds=100,
            focus_sessions_started=2,
            focus_sessions_completed=1,
            interventions_generated=4,
            interventions_accepted=3,
            intentional_use_responses=1,
            feedback_false_positives=0,
        )

    test_app.dependency_overrides[get_current_profile] = override_current_profile
    test_app.dependency_overrides[get_db] = override_get_db

    transport = httpx.ASGITransport(app=test_app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.get(
            "/api/v1/summaries/weekly",
            headers={"Authorization": "Bearer test-token"},
        )

    assert response.status_code == 200

    body = response.json()

    assert body["observed_usage_seconds"] == 100
    assert body["focus_sessions_started"] == 2
    assert body["focus_sessions_completed"] == 1
    assert body["interventions_generated"] == 4
    assert body["interventions_accepted"] == 3
    assert body["intentional_use_responses"] == 1
    assert body["feedback_false_positives"] == 0
    assert body["data_note"] == (
        "Observed values are aggregated metrics supplied by Android; responses come from "
        "the user. No clinical conclusion or causality is inferred."
    )


@pytest.mark.asyncio
async def test_weekly_summary_route_requires_authentication() -> None:
    test_app = FastAPI()
    test_app.include_router(router, prefix="/api/v1")
    test_app.add_exception_handler(AppError, app_error_handler)

    async def override_get_db():
        yield AsyncMock()

    test_app.dependency_overrides[get_db] = override_get_db

    transport = httpx.ASGITransport(app=test_app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://test",
    ) as client:
        response = await client.get("/api/v1/summaries/weekly")

    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    assert response.json() == {
        "error": {
            "code": "unauthorized",
            "message": "A valid anonymous session is required",
        }
    }
