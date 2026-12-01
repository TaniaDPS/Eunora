from datetime import datetime

from app.core.errors import ConflictError
from app.domain.enums import InterventionStatus

FINAL_INTERVENTION_STATES = {
    InterventionStatus.ACCEPTED,
    InterventionStatus.DISMISSED,
    InterventionStatus.REJECTED,
    InterventionStatus.INTENTIONAL_USE,
}


def validate_intervention_transition(
    *,
    current_status: InterventionStatus,
    current_postponed_until: datetime | None,
    next_status: InterventionStatus,
    next_postponed_until: datetime | None,
    now: datetime,
) -> None:
    if current_status in FINAL_INTERVENTION_STATES:
        raise ConflictError("A finalized intervention cannot be modified")
    if current_status == InterventionStatus.POSTPONED:
        if current_postponed_until is None:
            raise ConflictError("The postponed intervention has an invalid state")
        if now < current_postponed_until:
            raise ConflictError("The intervention cannot be answered before postponed_until")
    if current_status not in {InterventionStatus.PENDING, InterventionStatus.POSTPONED}:
        raise ConflictError("The intervention state does not allow a response")
    if next_status == InterventionStatus.PENDING:
        raise ConflictError("A response cannot transition an intervention to pending")
    if next_status == InterventionStatus.POSTPONED:
        if next_postponed_until is None or next_postponed_until <= now:
            raise ConflictError("A new postponement must end in the future")
    elif next_postponed_until is not None:
        raise ConflictError("Only a postponed response can include postponed_until")
