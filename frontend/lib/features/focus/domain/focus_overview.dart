import '../../home/domain/home_dashboard.dart';

/// Datos de presentación de 02.1, aislados de Flutter y de la fuente de datos.
/// Las actividades de agenda y el progreso de OBJETIVOS son conceptos distintos.
class FocusOverview {
  FocusOverview({
    required List<AgendaActivity> eligibleActivities,
    this.completedGoals,
    this.totalGoals,
  }) : eligibleActivities = List.unmodifiable(eligibleActivities);

  final List<AgendaActivity> eligibleActivities;
  final int? completedGoals;
  final int? totalGoals;

  /// La prioridad viene del repositorio; nunca se recomienda un elemento
  /// completado, sin identificador o sin un título disponible.
  AgendaActivity? get suggestedActivity {
    for (final activity in eligibleActivities) {
      if (!activity.completed &&
          activity.id.trim().isNotEmpty &&
          activity.title.trim().isNotEmpty) {
        return activity;
      }
    }
    return null;
  }

  String get progressText {
    if (completedGoals == null || totalGoals == null) {
      return 'Aún no hay progreso registrado';
    }
    return '$completedGoals de $totalGoals objetivos completados';
  }
}
