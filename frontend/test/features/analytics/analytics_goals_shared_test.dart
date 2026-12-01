import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/habits/habits.dart';
import 'package:eunora/features/focus/data/demo/demo_focus_preparation_repository.dart';
import 'package:eunora/features/focus/data/home_backed_focus_repository.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/focus/domain/focus_session_plan.dart';
import 'package:eunora/features/focus/domain/focus_session_progress.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Enfoque, Inicio, Progreso y Mis objetivos comparten el mismo proyecto',
    () async {
      final store = InMemoryFocusTaskCompletionStore();
      final goals = SharedGoalsRepository(
        taskCompletionStore: store,
        seedDemo: true,
      );
      final today = DateTime(2026, 10, 30);
      final habits = DemoHabitRepository(today: today);
      final home = DemoHomeRepository(
        date: today,
        goalsRepository: goals,
        habitRepository: habits,
      );
      final prep = DemoFocusPreparationRepository(goalsRepository: goals);
      final activity = (await home.loadToday()).activities.firstWhere(
        (a) => a.id == 'demo-proyecto',
      );
      final goal = (await goals.loadGoal('demo-proyecto'))!;
      final preparation = await prep.load(activity: activity);
      expect(
        goal.steps.map((step) => step.id),
        orderedEquals(preparation.steps.map((step) => step.id)),
      );
      expect(goal.completedSteps, 0);

      final progress = FocusSessionProgress(
        FocusSessionPlan(
          preparation: preparation,
          focusMinutes: 30,
          breakMinutes: 10,
          quietNotificationsRequested: false,
        ),
        taskCompletionStore: store,
      );
      for (final step in preparation.steps) {
        progress.toggleStep(step.id);
      }
      final updated = (await goals.loadGoal('demo-proyecto'))!;
      expect(updated.isCompleted, isFalse);
      expect(updated.completedSteps, 4);
      expect(
        (await home.loadToday()).activities
            .firstWhere((a) => a.id == 'demo-proyecto')
            .completed,
        isFalse,
      );
      await goals.setGoalCompleted('demo-proyecto', true);
      expect(
        (await home.loadToday()).activities
            .firstWhere((a) => a.id == 'demo-proyecto')
            .completed,
        isTrue,
      );
      final focusOverview = await HomeBackedFocusRepository(
        homeRepository: home,
        goalsRepository: goals,
      ).loadOverview();
      expect(focusOverview.completedGoals, 1);
      expect(
        focusOverview.eligibleActivities.any((a) => a.id == 'demo-proyecto'),
        isFalse,
      );
      final analytics = await GoalsBackedProgressRepository(
        goalsRepository: goals,
        homeRepository: home,
        baseRepository: DemoProgressRepository(),
      ).loadOverview();
      expect(
        analytics.goals
            .firstWhere((g) => g.id == 'demo-proyecto')
            .completedTasks,
        4,
      );
      expect(analytics.habitsCompletedToday, 1);
    },
  );

  test(
    'Marcar una tarea en Objetivos es visible desde el store de Enfoque',
    () async {
      final store = InMemoryFocusTaskCompletionStore();
      final goals = SharedGoalsRepository(
        taskCompletionStore: store,
        seedDemo: true,
      );
      await goals.setTaskCompleted('demo-proyecto', 'paso-borrador', true);
      expect(store.isCompleted('demo-proyecto', 'paso-borrador'), isTrue);
      expect((await goals.loadGoal('demo-proyecto'))!.completedSteps, 1);
    },
  );
}
