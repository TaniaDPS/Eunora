import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/features/focus/data/home_backed_focus_repository.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/goals/data/shared_goals_repository.dart';
import 'package:eunora/features/goals/domain/goals_data.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';

void main() {
  test(
    'Enfoque usa las actividades actuales del repositorio de Inicio',
    () async {
      final home = DemoHomeRepository(date: DateTime(2026, 10, 26));
      final focus = HomeBackedFocusRepository(
        homeRepository: home,
        previewCompletedGoals: 2,
        previewTotalGoals: 3,
      );
      final before = await focus.loadOverview();
      expect(before.suggestedActivity?.title, 'Trabajo proyecto');
      expect(before.progressText, '2 de 3 objetivos completados');

      await home.setActivityCompleted(
        activityId: 'demo-proyecto',
        completed: true,
      );
      final after = await focus.loadOverview();
      expect(after.suggestedActivity?.title, 'Reunión de equipo');
    },
  );

  test(
    'Un único objetivo pendiente aparece aun sin tareas ni agenda',
    () async {
      final goals = SharedGoalsRepository(
        taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      );
      addTearDown(goals.dispose);
      await goals.saveGoal(
        const EunoraGoal(
          id: 'unico',
          title: 'Objetivo único',
          category: GoalCategory.study,
          duration: GoalDuration.noDate,
          steps: [],
        ),
      );
      final focus = HomeBackedFocusRepository(
        homeRepository: EmptyHomeRepository(),
        goalsRepository: goals,
      );
      final overview = await focus.loadOverview();
      expect(overview.eligibleActivities.single.goalId, 'unico');
      expect(overview.eligibleActivities.single.isAgendaItem, isFalse);
      await goals.setGoalCompleted('unico', true);
      expect((await focus.loadOverview()).eligibleActivities, isEmpty);
      await goals.setGoalCompleted('unico', false);
      expect(
        (await focus.loadOverview()).eligibleActivities.single.goalId,
        'unico',
      );
    },
  );

  test('Sin datos muestra progreso vacío, no métricas inventadas', () async {
    final focus = HomeBackedFocusRepository(
      homeRepository: EmptyHomeRepository(),
    );
    final overview = await focus.loadOverview();
    expect(overview.suggestedActivity, isNull);
    expect(overview.progressText, 'Aún no hay progreso registrado');
  });
}
