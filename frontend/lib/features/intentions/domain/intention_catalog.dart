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
