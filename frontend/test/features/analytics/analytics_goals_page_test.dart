import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
}
