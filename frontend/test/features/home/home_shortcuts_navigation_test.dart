import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/analytics/analytics.dart';
import 'package:eunora/features/wellbeing/wellbeing.dart';
import 'package:eunora/features/home/home.dart';
import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/app/eunora_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  EunoraApp app() => EunoraApp(
    dependencies: AppDependencies(
      homeRepository: DemoHomeRepository(),
      analyticsRepository: DemoAnalyticsRepository(),
    ),
  );

  testWidgets('Inicio: Enfoque total abre 03.2 Tiempo y enfoque', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home_metric_focus_total')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsTimesPage), findsOneWidget);
    expect(find.text('Tiempo y enfoque'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inicio: Bienestar abre el registro y guarda valores', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home_metric_mood_energy')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsWellbeingPage), findsOneWidget);
    final register = find.byKey(const ValueKey('wellbeing_register_mood'));
    await tester.tap(register);
    await tester.pumpAndSettle();
    expect(find.byType(EunoraRegistrarAnimoEnergiaPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mood_value_4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('energy_value_3')));
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('mood_energy_save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsWellbeingPage), findsOneWidget);
    expect(find.byType(EunoraRegistrarAnimoEnergiaPage), findsNothing);
    await tester.tap(find.byKey(const ValueKey('wellbeing_back')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraHomePage), findsOneWidget);
    expect(MoodEnergyStore.shared.latest?.mood, 4);
    expect(MoodEnergyStore.shared.latest?.energy, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inicio: Mis objetivos abre el listado y cuenta solo activos', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
    );
    const goal = EunoraGoal(
      id: 'active',
      title: 'Objetivo activo',
      category: GoalCategory.study,
      duration: GoalDuration.continuous,
      steps: [],
    );
    await goals.saveGoal(goal);
    await goals.saveGoal(
      const EunoraGoal(
        id: 'done',
        title: 'Objetivo terminado',
        category: GoalCategory.study,
        duration: GoalDuration.continuous,
        steps: [],
        completed: true,
      ),
    );
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          goalsRepository: goals,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final count = find.byKey(const ValueKey('home_active_goal_count'));
    expect(tester.widget<Text>(count).data, '1');
    expect(find.text('Uso consciente'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home_metric_goals')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsGoalsPage), findsOneWidget);
    expect(find.text('Objetivo activo'), findsOneWidget);
    await goals.setGoalCompleted('active', true);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(EunoraAnalyticsGoalsPage))).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(count).data, '0');
    expect(tester.takeException(), isNull);
  });

  test('Las valoraciones se transforman en registros horarios sin inventar métricas', () async {
    final store = MoodEnergyStore();
    await store.save(mood: 5, energy: 2, note: 'Hoy fue distinto.');
    final records = await MoodEnergyWellbeingRepository(
      base: EmptyWellbeingRepository(),
      store: store,
    ).loadRecords();
    expect(records, hasLength(1));
    expect(records.single.mood, 5);
    expect(records.single.energy, 2);
    expect(records.single.socialMinutes, isNull);
    expect(store.latest?.note, 'Hoy fue distinto.');
  });

  for (final size in <Size>[
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets('Registrar ánimo se adapta a ${size.width}x${size.height}', (
      tester,
    ) async {
      viewport(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraRegistrarAnimoEnergiaPage(
            store: MoodEnergyStore(),
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mood_value_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('energy_value_5')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
