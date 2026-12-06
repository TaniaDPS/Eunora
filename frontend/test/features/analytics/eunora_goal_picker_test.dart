import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/features/goals/domain/goals_data.dart';
import 'package:eunora/shared/widgets/eunora_goal_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const goals = [
    EunoraGoal(
      id: 'z',
      title: 'Terminar informe',
      category: GoalCategory.study,
      duration: GoalDuration.thisMonth,
      steps: [],
    ),
    EunoraGoal(
      id: 'a',
      title: 'Cuidar mi salud',
      category: GoalCategory.wellbeing,
      duration: GoalDuration.continuous,
      steps: [],
    ),
  ];
  testWidgets('Selector dorado compacto, ordenado y con selección visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? result = 'untouched';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showEunoraGoalPicker(
                context: context,
                goals: goals,
                selectedId: 'z',
                noneValue: '__none__',
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    Future<void> open() async {
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.byKey(const ValueKey('eunora_selection_page')), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    final selected = find.byKey(const ValueKey('goal_picker_z'));
    expect(
      find.descendant(of: selected, matching: find.byIcon(Icons.check_circle)),
      findsOneWidget,
    );
    for (final key in ['goal_picker_z', 'goal_picker_a', 'goal_picker_none']) {
      final tile = find.byKey(ValueKey(key));
      final row = find.descendant(of: tile, matching: find.byType(ListTile));
      final indicator = find.descendant(
        of: tile,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Icon &&
              (widget.icon == Icons.check_circle ||
                  widget.icon == Icons.circle_outlined),
        ),
      );
      expect(
        tester.getCenter(indicator).dy,
        closeTo(tester.getCenter(row).dy, 1),
      );
    }

    expect(
      tester
          .widget<Material>(
            find
                .descendant(of: selected, matching: find.byType(Material))
                .first,
          )
          .color,
      EunoraTokens.amber100,
    );
    expect(
      tester.getTopLeft(find.text('Cuidar mi salud')).dy,
      lessThan(tester.getTopLeft(find.text('Terminar informe')).dy),
    );
    final scrollable = find.descendant(
      of: find.byKey(const ValueKey('eunora_goal_choices_list')),
      matching: find.byType(Scrollable),
    );
    expect(
      tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
      closeTo(0, 1),
    );
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await open();
    await tester.tap(find.text('Sin objetivo'));
    await tester.pumpAndSettle();
    expect(result, '__none__');
    await open();
    await tester.tap(find.text('Cuidar mi salud'));
    await tester.pumpAndSettle();
    expect(result, 'a');
    expect(tester.takeException(), isNull);
  });
}
