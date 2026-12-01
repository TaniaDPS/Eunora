import '../../home/domain/home_repository.dart';
import '../domain/goals_data.dart';
import '../../messages_interventions/domain/messages_interventions.dart';
import '../domain/progress_data.dart';
import 'demo/demo_progress_repository.dart';

/// Progreso y Objetivos consumen el MISMO listado. Hábitos son los de Inicio.
class GoalsBackedProgressRepository implements ProgressRepository {
  const GoalsBackedProgressRepository({
    required this.goalsRepository,
    required this.homeRepository,
    required this.baseRepository,
    this.messagesRepository,
    this.periodCountersFromBase = false,
  });
  final GoalsRepository goalsRepository;
  final HomeRepository homeRepository;
  final ProgressRepository baseRepository;
  final MessagesInterventionsRepository? messagesRepository;
  final bool periodCountersFromBase;
  bool get isDemo => baseRepository is DemoProgressRepository;

  @override
  Future<ProgressOverview> loadOverview() async {
    final base = await baseRepository.loadOverview();
    final goals = await goalsRepository.loadGoals();
    final home = await homeRepository.loadToday();
    final messageRepository = messagesRepository;
    final messages = messageRepository == null
        ? base.messages
        : (await messageRepository.loadMessages())
              .map((message) => message.text)
              .toList(growable: false);
    return ProgressOverview(
      // Estos contadores son del estado actual. Todavía NO hay marcas de
      // tiempo para afirmar que se completaron específicamente esta semana.
      goalsCompletedThisWeek: periodCountersFromBase
          ? base.goalsCompletedThisWeek
          : goals.isEmpty
          ? null
          : goals.where((g) => g.isCompleted).length,
      goalsPlannedThisWeek: periodCountersFromBase
          ? base.goalsPlannedThisWeek
          : goals.isEmpty
          ? null
          : goals.length,
      habitsCompletedToday: home.metrics.completedHabits,
      habitsPlannedToday: home.metrics.totalHabits,
      interventionsTaken: base.interventionsTaken,
      pausesTaken: base.pausesTaken,
      helpfulInterventions: base.helpfulInterventions,
      goals: [
        for (final g in goals)
          ProgressGoal(
            id: g.id,
            title: g.title,
            category: switch (g.category) {
              GoalCategory.wellbeing => 'Cuidado personal',
              GoalCategory.study => 'Estudio',
              GoalCategory.personal => 'Personal',
              GoalCategory.work => 'Trabajo',
              GoalCategory.other => 'Otro',
            },
            completedTasks: g.completedSteps,
            totalTasks: g.totalSteps,
            kind: switch (g.category) {
              GoalCategory.wellbeing => ProgressGoalKind.wellbeing,
              GoalCategory.study => ProgressGoalKind.study,
              _ => ProgressGoalKind.other,
            },
          ),
      ],
      messages: messages,
      suggestions: base.suggestions,
    );
  }
}
