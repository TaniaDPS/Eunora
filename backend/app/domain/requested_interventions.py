"""User-requested suggestions, never detector evidence."""

MANUAL_STRATEGY = "user_requested"
MANUAL_VERSION = "user-requested-v1"
MANUAL_PREFIX = "user_requested:"

# Public preset copy, matching the existing notification catalog.
PRESET_MESSAGES: dict[str, str] = {
    "eunora.social_media.mindful_use.v1": (
        "¿Te gustaría hacer una pausa y elegir con calma cómo seguir usando las redes?"
    ),
    "eunora.social_media.care_for_time.v1": (
        "Regálate una pausa sin pantalla y cuida el tiempo que quieres dedicar al teléfono."
    ),
    "eunora.social_media.disconnect_to_rest.v1": (
        "¿Qué tal una pausa sin pantalla para darte espacio para descansar?"
    ),
    "eunora.focus_study.one_thing.v1": (
        "Una pausa breve puede ayudarte a volver a una sola tarea. ¿Te animas?"
    ),
    "eunora.focus_study.calm_attention.v1": (
        "¿Te serviría una pausa para respirar y retomar el estudio con calma?"
    ),
    "eunora.focus_study.respect_focus_time.v1": (
        "Tómate una pausa breve si la necesitas y vuelve a tu tiempo de concentración."
    ),
    "eunora.rest.make_space.v1": (
        "Regálate una pausa sin pantalla. Tu tiempo de descanso también importa."
    ),
    "eunora.rest.recover_energy.v1": (
        "¿Qué tal una pausa sin pantalla para recuperar energía a tu ritmo?"
    ),
    "eunora.rest.without_pressure.v1": (
        "Puedes hacer una pausa sin exigirte nada más. Descansar también está bien."
    ),
    "eunora.organization_goals.without_pressure.v1": (
        "Haz una pausa para organizar tu día con calma, sin exigirte de más."
    ),
    "eunora.organization_goals.step_by_step.v1": (
        "Una pausa breve puede ayudarte a elegir el siguiente paso hacia tus objetivos."
    ),
    "eunora.organization_goals.priorities.v1": (
        "¿Te gustaría hacer una pausa y volver a lo que realmente importa para ti?"
    ),
    "eunora.emotional_wellbeing.listen_to_feelings.v1": (
        "Haz una pausa si quieres y date un momento para escuchar cómo te sientes."
    ),
    "eunora.emotional_wellbeing.patience.v1": (
        "¿Te serviría una pausa para respirar y tratarte con paciencia?"
    ),
    "eunora.emotional_wellbeing.without_comparison.v1": (
        "Date una pausa a tu ritmo, sin compararte con nadie."
    ),
}


def recommended_exercise(preset: str) -> str:
    if preset.startswith(("eunora.social_media.", "eunora.rest.")):
        return "screenBreak"
    return "breathing"
