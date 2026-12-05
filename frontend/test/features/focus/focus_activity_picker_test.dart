import 'dart:async';

import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/features/focus/domain/focus_overview.dart';
import 'package:eunora/features/focus/widgets/focus_activity_picker.dart';
import 'package:eunora/features/focus/widgets/focus_activity_tile.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:eunora/shared/widgets/eunora_goal_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final date = DateTime(2026, 12, 4, 10);
  final goal = AgendaActivity(
    id: 'goal:g',
    startsAt: date,
    title: 'Proyecto',
    category: AgendaCategory.study,
    completed: false,
    hasFixedTime: false,
    goalId: 'g',
    isAgendaItem: false,
  );
  final task = AgendaActivity(
    id: 'task:t',
    startsAt: date,
    title: 'Redactar',
    category: AgendaCategory.study,
    completed: false,
    hasFixedTime: false,
    goalId: 'g',
    taskId: 't',
    isAgendaItem: false,
  );
  final activity = AgendaActivity(
    id: 'a',
    startsAt: date,
    title: 'Leer',
    category: AgendaCategory.personal,
    completed: false,
  );
  final overview = FocusOverview(eligibleActivities: [activity, task, goal]);

  testWidgets('loads immediately, retries and confirms one choice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final first = Completer<FocusOverview>();
    var requests = 0;
    String? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showFocusActivityPicker(
                  context: context,
                  selectedId: goal.id,
                  load: () {
                    requests++;
                    return requests == 1
                        ? first.future
                        : Future.value(overview);
                  },
                );
                chosen = result?.activity.id;
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Cargando actividades…'), findsOneWidget);
    final confirm = find.byKey(const ValueKey('focus_picker_confirm'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    first.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.text('No pudimos cargar tus actividades.'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(requests, 2);
    expect(find.text('Enfoque libre'), findsNothing);
    final goalTile = find.byKey(const ValueKey('focus_picker_goal:g'));
    final taskTile = find.byKey(const ValueKey('focus_picker_task:t'));
    final activityTile = find.byKey(const ValueKey('focus_picker_a'));
    expect(
      tester.getTopLeft(goalTile).dy,
      lessThan(tester.getTopLeft(taskTile).dy),
    );
    expect(tester.widget<FocusActivityTile>(goalTile).selected, isTrue);
    final goalIcon = find.descendant(
      of: goalTile,
      matching: find.byType(CircleAvatar),
    );
    final taskIcon = find.descendant(
      of: taskTile,
      matching: find.byType(CircleAvatar),
    );
    expect(
      tester.getCenter(taskIcon).dx,
      closeTo(tester.getCenter(goalIcon).dx, 0.5),
    );
    for (final card in [goalTile, taskTile, activityTile]) {
      final row = find.descendant(of: card, matching: find.byType(ListTile));
      final indicator = find.descendant(
        of: card,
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

    final tile = tester.widget<EunoraGoalChoiceTile>(
      find.descendant(
        of: activityTile,
        matching: find.byType(EunoraGoalChoiceTile),
      ),
    );
    expect(tile.activityTone, isTrue);
    final card = tester.widget<Material>(
      find.descendant(of: activityTile, matching: find.byType(Material)).first,
    );
    expect(card.color, EunoraTokens.teal50);
    await tester.tap(find.text('Objetivos'));
    await tester.pumpAndSettle();
    expect(goalTile, findsNothing);
    expect(taskTile, findsNothing);
    await tester.tap(activityTile);
    await tester.pumpAndSettle();
    expect(chosen, isNull);
    expect(tester.widget<FocusActivityTile>(activityTile).selected, isTrue);
    await tester.tap(find.text('Objetivos'));
    await tester.pumpAndSettle();
    expect(tester.widget<FocusActivityTile>(goalTile).selected, isFalse);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(chosen, activity.id);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'tasks are grouped with their actual goal, even with equal names',
    (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final secondGoal = AgendaActivity(
        id: 'goal:g2',
        startsAt: date,
        title: goal.title,
        category: AgendaCategory.study,
        completed: false,
        hasFixedTime: false,
        goalId: 'g2',
        isAgendaItem: false,
      );
      final secondTask = AgendaActivity(
        id: 'task:t2',
        startsAt: date,
        title: 'Revisar',
        category: AgendaCategory.study,
        completed: false,
        hasFixedTime: false,
        goalId: 'g2',
        taskId: 't2',
        isAgendaItem: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  await showFocusActivityPicker(
                    context: context,
                    selectedId: null,
                    load: () async => FocusOverview(
                      eligibleActivities: [secondTask, task, secondGoal, goal],
                    ),
                  );
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('focus_goal_group_g'));
      final second = find.byKey(const ValueKey('focus_goal_group_g2'));
      expect(
        find.descendant(
          of: first,
          matching: find.byKey(const ValueKey('focus_picker_task:t')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: second,
          matching: find.byKey(const ValueKey('focus_picker_task:t2')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: first,
          matching: find.byKey(const ValueKey('focus_picker_task:t2')),
        ),
        findsNothing,
      );
      expect(find.text('Tareas de este objetivo'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a single goal without tasks can be selected', (tester) async {
    String? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showFocusActivityPicker(
                  context: context,
                  selectedId: null,
                  load: () async => FocusOverview(eligibleActivities: [goal]),
                );
                chosen = result?.activity.id;
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.text('1 opción'), findsOneWidget);
    expect(find.text('Proyecto'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('focus_picker_goal:g')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('focus_picker_confirm')));
    await tester.pumpAndSettle();
    expect(chosen, goal.id);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty selector is explicit and cancellation changes nothing', (
    tester,
  ) async {
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showFocusActivityPicker(
                  context: context,
                  selectedId: 'missing',
                  load: () async => FocusOverview(eligibleActivities: []),
                );
                closed = result == null;
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(
      find.text('No tienes objetivos o tareas disponibles.'),
      findsOneWidget,
    );
    expect(
      find.text('No tienes otras actividades disponibles para hoy.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('focus_picker_confirm')),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });
}
