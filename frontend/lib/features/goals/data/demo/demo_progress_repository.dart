import '../../domain/progress_data.dart';

/// Ejemplo visual de Figma, con cifras y textos SIMULADOS.
/// No representa registros del teléfono, el backend o el usuario real.
class DemoProgressRepository implements ProgressRepository {
  @override
  Future<ProgressOverview> loadOverview() async => const ProgressOverview(
    goalsCompletedThisWeek: 3,
    goalsPlannedThisWeek: 5,
    habitsCompletedToday: 1,
    habitsPlannedToday: 3,
    interventionsTaken: 3,
    pausesTaken: 1,
    helpfulInterventions: 3,
    goals: [
      ProgressGoal(
        id: 'mental-health',
        title: 'Cuidar mi salud mental',
        category: 'Cuidado personal',
        completedTasks: 2,
        totalTasks: 3,
        kind: ProgressGoalKind.wellbeing,
      ),
      ProgressGoal(
        id: 'project-work',
        title: 'Trabajo proyecto',
        category: 'Estudio',
        completedTasks: 3,
        totalTasks: 4,
        kind: ProgressGoalKind.study,
      ),
    ],
    messages: ['Estoy construyendo la vida que quiero paso a paso.'],
    suggestions: [
      'Cuando meditas antes de comenzar, sueles avanzar en más objetivos. '
          'Tómate unos minutos para ti y empieza a tu ritmo.',
    ],
  );
}
