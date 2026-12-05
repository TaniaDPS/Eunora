import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  for (final size in [
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets('03.8/03.9 en $size sin solapamiento', (tester) async {
      viewport(tester, size);
      final goals = SharedGoalsRepository(
        taskCompletionStore: InMemoryFocusTaskCompletionStore(),
        seedDemo: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsGoalsPage(
            repository: goals,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('goals_title')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('goals_card_demo-proyecto')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('goals_create')));
      await tester.pumpAndSettle();
      expect(find.byType(EunoraGoalEditorPage), findsOneWidget);
      expect(find.byKey(const ValueKey('goal_title_field')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Crear un objetivo desde el estado vacío', (tester) async {
    viewport(tester, const Size(360, 800));
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsGoalsPage(
          repository: goals,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('goals_empty')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('goals_create')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('goal_title_field')),
      'Aprender Flutter',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('goal_add_step')));
    await tester.tap(find.byKey(const ValueKey('goal_add_step')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'Crear mi pantalla');
    await tester.ensureVisible(find.byKey(const ValueKey('goal_save')));
    await tester.tap(find.byKey(const ValueKey('goal_save')));
    await tester.pumpAndSettle();
    final saved = await goals.loadGoals();
    expect(saved.single.title, 'Aprender Flutter');
    expect(saved.single.totalSteps, 1);
    expect(tester.takeException(), isNull);
  });

  for (final editing in [false, true]) {
    testWidgets('Botones fijos al desplazar el objetivo (edición: $editing)', (
      tester,
    ) async {
      viewport(tester, const Size(360, 800));
      final goals = SharedGoalsRepository(
        taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      );
      final goal = EunoraGoal(
        id: 'fixed',
        title: 'Objetivo de prueba',
        category: GoalCategory.study,
        duration: GoalDuration.thisMonth,
        steps: List.generate(
          12,
          (i) => GoalStep(id: 'step-$i', title: 'Tarea $i'),
        ),
      );
      await goals.saveGoal(goal);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraGoalEditorPage(
            repository: goals,
            goal: editing ? goal : null,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('goal_save'));
      final archive = find.byKey(const ValueKey('goal_delete'));
      final scroll = find.byKey(const ValueKey('goal_editor_scroll'));
      final footer = find.byKey(const ValueKey('goal_editor_footer'));
      final nav = find.byKey(const ValueKey('nav_tab_0'));
      expect(find.byKey(const ValueKey('goal_completed')), findsNothing);
      expect(archive, findsNothing);
      if (!editing) {
        final add = find.byKey(const ValueKey('goal_add_step'));
        for (var i = 0; i < 8; i++) {
          await tester.ensureVisible(add);
          await tester.tap(add);
          await tester.pumpAndSettle();
        }
      }
      final before = tester.getRect(save);
      expect(
        tester.getRect(footer).bottom,
        lessThanOrEqualTo(tester.getRect(nav).top),
      );
      expect(
        tester.getRect(scroll).bottom,
        lessThanOrEqualTo(tester.getRect(footer).top),
      );
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(of: scroll, matching: find.byType(Scrollable))
                .first,
          )
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      position.jumpTo(0);
      await tester.pumpAndSettle();
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
      expect(tester.getRect(save), before);
      expect(tester.takeException(), isNull);
    });
  }
}
