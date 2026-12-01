from datetime import UTC, datetime, timedelta

import pytest

from app.core.errors import ConflictError
from app.domain.enums import InterventionStatus
from app.services.intervention_state import validate_intervention_transition

NOW = datetime(2026, 8, 29, 12, 0, tzinfo=UTC)
FINAL_STATES = (
    InterventionStatus.ACCEPTED,
    InterventionStatus.DISMISSED,
    InterventionStatus.REJECTED,
    InterventionStatus.INTENTIONAL_USE,
)


@pytest.mark.parametrize("next_status", (*FINAL_STATES, InterventionStatus.POSTPONED))
def test_pending_accepts_every_documented_response(next_status: InterventionStatus) -> None:
    postponed_until = NOW + timedelta(minutes=10) if next_status == "postponed" else None

    validate_intervention_transition(
        current_status=InterventionStatus.PENDING,
        current_postponed_until=None,
        next_status=next_status,
        next_postponed_until=postponed_until,
        now=NOW,
    )


def test_postponed_cannot_be_answered_before_deadline() -> None:
    with pytest.raises(ConflictError):
        validate_intervention_transition(
            current_status=InterventionStatus.POSTPONED,
            current_postponed_until=NOW + timedelta(minutes=1),
            next_status=InterventionStatus.ACCEPTED,
            next_postponed_until=None,
            now=NOW,
        )


def test_due_postponement_can_be_postponed_again() -> None:
    validate_intervention_transition(
        current_status=InterventionStatus.POSTPONED,
        current_postponed_until=NOW - timedelta(seconds=1),
        next_status=InterventionStatus.POSTPONED,
        next_postponed_until=NOW + timedelta(minutes=5),
        now=NOW,
    )


@pytest.mark.parametrize("current_status", FINAL_STATES)
def test_finalized_intervention_rejects_changes(current_status: InterventionStatus) -> None:
    with pytest.raises(ConflictError):
        validate_intervention_transition(
            current_status=current_status,
            current_postponed_until=None,
            next_status=InterventionStatus.REJECTED,
            next_postponed_until=None,
            now=NOW,
        )
