import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/analytics/analytics.dart';
import 'package:eunora/features/focus/data/home_backed_focus_repository.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/goals/goals.dart';

void main() {
  testWidgets('Desde Inicio, Tiempos > Resumen abre Analítica 03.1', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          analyticsRepository: DemoAnalyticsRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home_metric_focus_total')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsTimesPage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('times_tab_resumen')));
    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsPage), findsOneWidget);
    expect(find.byType(EunoraAnalyticsTimesPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('Eliminar el objetivo quita su actividad de Inicio y Enfoque', () async {
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      seedDemo: true,
    );
    final home = DemoHomeRepository(
      date: DateTime(2026, 10, 30),
      goalsRepository: goals,
    );
    final focus = HomeBackedFocusRepository(
      homeRepository: home,
      goalsRepository: goals,
    );

    expect(
      (await home.loadToday()).activities.any((a) => a.id == 'demo-proyecto'),
      isTrue,
    );
    expect(
      (await focus.loadOverview()).eligibleActivities.any(
        (a) => a.id == 'demo-proyecto',
      ),
      isTrue,
    );

    await goals.deleteGoal('demo-proyecto');

    final dashboard = await home.loadToday();
    expect(dashboard.activities.any((a) => a.id == 'demo-proyecto'), isFalse);
    expect(dashboard.activities.any((a) => a.id == 'demo-reunion'), isTrue);
    expect(
      (await focus.loadOverview()).eligibleActivities.any(
        (a) => a.id == 'demo-proyecto',
      ),
      isFalse,
    );
    await expectLater(
      home.setActivityCompleted(activityId: 'demo-proyecto', completed: true),
      throwsStateError,
    );
  });

  test('Renombrar el objetivo cambia la actividad sin alterar su ID', () async {
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      seedDemo: true,
    );
    final home = DemoHomeRepository(goalsRepository: goals);
    final goal = (await goals.loadGoal('demo-proyecto'))!;
    await goals.saveGoal(goal.copyWith(title: 'Proyecto actualizado'));

    final activity = (await home.loadToday()).activities.firstWhere(
      (a) => a.id == 'demo-proyecto',
    );
    expect(activity.title, 'Proyecto actualizado');
  });

  test(
    'El demo independiente conserva su actividad sin GoalsRepository',
    () async {
      final home = DemoHomeRepository();
      expect(
        (await home.loadToday()).activities.any((a) => a.id == 'demo-proyecto'),
        isTrue,
      );
    },
  );
}
