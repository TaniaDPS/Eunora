package com.example.eunora.reminders

/** Fixed wellbeing prompts, not user text or claims of additional detection. */
internal object InterventionNoticeCopy {
    private val messages = mapOf(
        "social_media" to "¿Te vendría bien una pausa sin pantalla para cuidar tu tiempo en redes?",
        "eunora.social_media.mindful_use.v1" to "¿Te gustaría hacer una pausa y elegir con calma cómo seguir usando las redes?",
        "eunora.social_media.care_for_time.v1" to "Regálate una pausa sin pantalla y cuida el tiempo que quieres dedicar al teléfono.",
        "eunora.social_media.disconnect_to_rest.v1" to "¿Qué tal una pausa sin pantalla para darte espacio para descansar?",
        "focus_study" to "Haz una pausa breve si te ayuda y retoma tu actividad con calma.",
        "eunora.focus_study.one_thing.v1" to "Una pausa breve puede ayudarte a volver a una sola tarea. ¿Te animas?",
        "eunora.focus_study.calm_attention.v1" to "¿Te serviría una pausa para respirar y retomar el estudio con calma?",
        "eunora.focus_study.respect_focus_time.v1" to "Tómate una pausa breve si la necesitas y vuelve a tu tiempo de concentración.",
        "rest" to "¿Te gustaría hacer una pausa sin pantalla y darle espacio a tu descanso?",
        "eunora.rest.make_space.v1" to "Regálate una pausa sin pantalla. Tu tiempo de descanso también importa.",
        "eunora.rest.recover_energy.v1" to "¿Qué tal una pausa sin pantalla para recuperar energía a tu ritmo?",
        "eunora.rest.without_pressure.v1" to "Puedes hacer una pausa sin exigirte nada más. Descansar también está bien.",
        "organization_goals" to "¿Te serviría una pausa para ordenar tus ideas y elegir tu próximo paso?",
        "eunora.organization_goals.without_pressure.v1" to "Haz una pausa para organizar tu día con calma, sin exigirte de más.",
        "eunora.organization_goals.step_by_step.v1" to "Una pausa breve puede ayudarte a elegir el siguiente paso hacia tus objetivos.",
        "eunora.organization_goals.priorities.v1" to "¿Te gustaría hacer una pausa y volver a lo que realmente importa para ti?",
        "emotional_wellbeing" to "¿Te gustaría hacer una pausa y darte un momento para ti?",
        "eunora.emotional_wellbeing.listen_to_feelings.v1" to "Haz una pausa si quieres y date un momento para escuchar cómo te sientes.",
        "eunora.emotional_wellbeing.patience.v1" to "¿Te serviría una pausa para respirar y tratarte con paciencia?",
        "eunora.emotional_wellbeing.without_comparison.v1" to "Date una pausa a tu ritmo, sin compararte con nadie."
    )
    fun message(code: String, reason: String = "generic"): String {
        val prompt = messages[code] ?: "¿Te gustaría hacer una pausa breve? Tú decides cómo continuar."
        val prefix = when (reason) {
            "recreational_limit" -> "Llegaste al límite recreativo que elegiste. "
            "rest_period" -> "Estás en tu horario de descanso. "
            else -> ""
        }
        return prefix + prompt
    }
}
