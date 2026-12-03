/// Catálogo demostrativo de la pantalla 01.1.
/// Solo contiene las cinco áreas y sus sugerencias predefinidas.
class IntentionArea {
  const IntentionArea({
    required this.id,
    required this.label,
    required this.suggestions,
  });

  final String id;
  final String label;
  final List<String> suggestions;
}

const intentionAreas = <IntentionArea>[
  IntentionArea(
    id: 'redes',
    label: 'Tiempo en redes',
    suggestions: [
      'Usar las redes con más conciencia',
      'Cuidar el tiempo que paso en el teléfono',
      'Desconectarme cuando necesite descansar',
    ],
  ),
  IntentionArea(
    id: 'enfoque',
    label: 'Enfoque y estudio',
    suggestions: [
      'Enfocarme en una cosa a la vez',
      'Estudiar con más calma y atención',
      'Respetar mis tiempos de concentración',
    ],
  ),
  IntentionArea(
    id: 'descanso',
    label: 'Descanso',
    suggestions: [
      'Dar espacio a mis momentos de descanso',
      'Desconectarme para recuperar energía',
      'Descansar sin sentir que debo hacer más',
    ],
  ),
  IntentionArea(
    id: 'organizacion',
    label: 'Organización y objetivos',
    suggestions: [
      'Organizar mi día sin exigirme de más',
      'Avanzar paso a paso hacia mis objetivos',
      'Priorizar lo que realmente importa',
    ],
  ),
  IntentionArea(
    id: 'bienestar',
    label: 'Bienestar emocional',
    suggestions: [
      'Escuchar cómo me siento cada día',
      'Tratarme con más paciencia',
      'Cuidar mi bienestar sin compararme',
    ],
  ),
];

IntentionArea? findIntentionArea(String id) {
  for (final area in intentionAreas) {
    if (area.id == id) return area;
  }
  return null;
}

/// Stable public identifiers for the existing catalog. Never reuse a key for
/// a different statement. Older clients may still return custom_local rows.
const intentionPresetKeys = <String, List<String>>{
  'redes': [
    'eunora.social_media.mindful_use.v1',
    'eunora.social_media.care_for_time.v1',
    'eunora.social_media.disconnect_to_rest.v1',
  ],
  'enfoque': [
    'eunora.focus_study.one_thing.v1',
    'eunora.focus_study.calm_attention.v1',
    'eunora.focus_study.respect_focus_time.v1',
  ],
  'descanso': [
    'eunora.rest.make_space.v1',
    'eunora.rest.recover_energy.v1',
    'eunora.rest.without_pressure.v1',
  ],
  'organizacion': [
    'eunora.organization_goals.without_pressure.v1',
    'eunora.organization_goals.step_by_step.v1',
    'eunora.organization_goals.priorities.v1',
  ],
  'bienestar': [
    'eunora.emotional_wellbeing.listen_to_feelings.v1',
    'eunora.emotional_wellbeing.patience.v1',
    'eunora.emotional_wellbeing.without_comparison.v1',
  ],
};

const intentionApiAreas = <String, String>{
  'redes': 'social_media',
  'enfoque': 'focus_study',
  'descanso': 'rest',
  'organizacion': 'organization_goals',
  'bienestar': 'emotional_wellbeing',
};

String? intentionPresetKey(String categoryId, String? title) {
  final area = findIntentionArea(categoryId);
  final index = area?.suggestions.indexOf(title ?? '') ?? -1;
  return index < 0 ? null : intentionPresetKeys[categoryId]![index];
}

String? intentionPresetTitle(String categoryId, String? key) {
  final index = intentionPresetKeys[categoryId]?.indexOf(key ?? '') ?? -1;
  return index < 0 ? null : findIntentionArea(categoryId)!.suggestions[index];
}
