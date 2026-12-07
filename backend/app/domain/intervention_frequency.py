"""Current generation policy; historical preset conversion belongs only in Alembic."""

from app.domain.enums import SuggestionFrequency

FREQUENCY_LIMITS = {
    SuggestionFrequency.FREQUENT: 4,
    SuggestionFrequency.BALANCED: 2,
    SuggestionFrequency.CALM: 1,
}
DEFAULT_INTERVENTION_LIMIT = FREQUENCY_LIMITS[SuggestionFrequency.BALANCED]
MAX_INTERVENTIONS_PER_24_HOURS = FREQUENCY_LIMITS[SuggestionFrequency.FREQUENT]


def effective_intervention_limit(value: int) -> int:
    """Retain stored custom limits while enforcing the global product ceiling."""
    return max(0, min(value, MAX_INTERVENTIONS_PER_24_HOURS))
