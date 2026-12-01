import '../../goals/domain/goals_data.dart';
import '../../home/domain/home_dashboard.dart';
import '../../home/domain/home_repository.dart';
import '../domain/focus_overview.dart';
import '../domain/focus_repository.dart';

/// La agenda de Inicio es la fuente de actividades elegibles. El total de
/// OBJETIVOS se obtiene del mismo repositorio que Analítica cuando existe.
class HomeBackedFocusRepository implements FocusRepository {
  const HomeBackedFocusRepository({
    required this.homeRepository,
    this.goalsRepository,
    this.previewCompletedGoals,
    this.previewTotalGoals,
  });

  final HomeRepository homeRepository;
  final GoalsRepository? goalsRepository;
  // Solo compatibilidad con demos anteriores sin repositorio de objetivos.
  final int? previewCompletedGoals;
  final int? previewTotalGoals;

  @override
  Future<FocusOverview> loadOverview() async {
    final home = await homeRepository.loadToday();
    final eligible =
        home.activities
            .where(
              (activity) =>
                  !activity.completed &&
                  // Una proyección de hábito no es un elemento vinculable de Agenda.
                  (activity.isAgendaItem || activity.goalId != null),
            )
            .toList()
          ..sort((a, b) {
            final priority = (a.category == AgendaCategory.study ? 0 : 1)
                .compareTo(b.category == AgendaCategory.study ? 0 : 1);
            return priority != 0 ? priority : a.startsAt.compareTo(b.startsAt);
          });
    final goals = await goalsRepository?.loadGoals();
    for (final goal in goals ?? <EunoraGoal>[]) {
      if (goal.isCompleted) continue;
      final category = switch (goal.category) {
        GoalCategory.study => AgendaCategory.study,
        GoalCategory.personal => AgendaCategory.personal,
        GoalCategory.wellbeing => AgendaCategory.wellbeing,
        GoalCategory.work => AgendaCategory.work,
        _ => AgendaCategory.other,
      };
      eligible.add(
        AgendaActivity(
          id: 'goal:${goal.id}',
          startsAt: home.date,
          title: goal.title,
          category: category,
          completed: false,
          hasFixedTime: false,
          goalId: goal.id,
          isAgendaItem: false,
        ),
      );
      for (final step in goal.steps.where((s) => !s.completed)) {
        eligible.add(
          AgendaActivity(
            id: 'task:${step.id}',
            startsAt: home.date,
            title: step.title,
            category: category,
            completed: false,
            hasFixedTime: false,
            goalId: goal.id,
            taskId: step.id,
            isAgendaItem: false,
          ),
        );
      }
    }
    return FocusOverview(
      eligibleActivities: eligible,
      completedGoals: goals == null
          ? previewCompletedGoals
          : goals.where((goal) => goal.isCompleted).length,
      totalGoals: goals?.length ?? previewTotalGoals,
    );
  }
}
