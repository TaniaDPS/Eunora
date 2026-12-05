import 'dart:convert';

import 'package:eunora/core/api/api_focus_preparation.dart';
import 'package:eunora/core/api/api_focus_sessions.dart';
import 'package:eunora/features/focus/data/demo/demo_focus_preparation_repository.dart';
import 'package:eunora/features/focus/data/home_backed_focus_repository.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/focus/domain/focus_session_plan.dart';
import 'package:eunora/features/focus/pages/focus_page.dart';
import 'package:eunora/features/focus/widgets/focus_activity_tile.dart';
import 'package:eunora/features/goals/data/shared_goals_repository.dart';
import 'package:eunora/features/goals/domain/goals_data.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_focus_sessions_test.dart'
    show FocusHarness, FocusServer, goalId, taskId;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  EunoraGoal goal(String id, {List<GoalStep> steps = const []}) => EunoraGoal(
    id: id,
    title: id,
    category: GoalCategory.wellbeing,
    duration: GoalDuration.noDate,
    steps: steps,
  );

  testWidgets(
    'refreshes goals and tasks on each picker opening and keeps free focus after returning',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final tasks = InMemoryFocusTaskCompletionStore();
      final goals = SharedGoalsRepository(taskCompletionStore: tasks);
      await goals.saveGoal(goal('Inicial'));
      final repository = HomeBackedFocusRepository(
        homeRepository: EmptyHomeRepository(),
        goalsRepository: goals,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraFocusPage(
            repository: repository,
            goalsRepository: goals,
            preparationRepository: DemoFocusPreparationRepository(
              goalsRepository: goals,
            ),
            taskCompletionStore: tasks,
            onTabSelected: (_) {},
            onGoHome: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usar actividad'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 12; i++) {
        await goals.saveGoal(goal('Otro $i'));
      }
      await goals.saveGoal(
        goal(
          'Nuevo',
          steps: const [GoalStep(id: 'paso', title: 'Paso nuevo')],
        ),
      );
      Future<void> pick(String title) async {
        await tester.tap(find.bySemanticsLabel('Cambiar objetivo'));
        await tester.pumpAndSettle();
        final sheet = find.byType(BottomSheet);
        final item = find.descendant(of: sheet, matching: find.text(title));
        await tester.scrollUntilVisible(
          item,
          220,
          scrollable: find.descendant(
            of: sheet,
            matching: find.byType(Scrollable),
          ),
        );
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        if (title == 'Tarea recién creada') {
          final tile = find.widgetWithText(FocusActivityTile, title);
          expect(
            find.descendant(
              of: tile,
              matching: find.textContaining('Objetivo: Nuevo'),
            ),
            findsOneWidget,
          );
          final activity = tester.widget<FocusActivityTile>(tile).activity;
          expect(activity.goalId, 'Nuevo');
          expect(activity.taskId, 'reciente');
        }
        await tester.tap(item);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('focus_picker_confirm')));
        await tester.pumpAndSettle();
      }

      await pick('Nuevo');
      expect(find.text('Nuevo'), findsOneWidget);
      expect(find.text('Paso nuevo'), findsOneWidget);
      await goals.saveGoal(
        goal(
          'Nuevo',
          steps: const [GoalStep(id: 'reciente', title: 'Tarea recién creada')],
        ),
      );
      await pick('Tarea recién creada');
      expect(find.text('Tarea recién creada'), findsWidgets);
      expect(find.text('Paso nuevo'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Cambiar objetivo'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Enfoque libre'),
        ),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Volver a Elegir actividad'));
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getCenter(find.text('Iniciar un enfoque libre')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Enfoque libre'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final task in [false, true]) {
    test(
      'API selection of ${task ? 'task' : 'goal'} uses real ownership and survives restoration',
      () async {
        final h = FocusHarness(FocusServer());
        await h.api.sessions.connect();
        final activity = AgendaActivity(
          id: task ? 'task:$taskId' : 'goal:$goalId',
          startsAt: DateTime(2026),
          title: 'Texto privado',
          category: AgendaCategory.study,
          completed: false,
          hasFixedTime: false,
          goalId: goalId,
          taskId: task ? taskId : null,
          isAgendaItem: false,
        );
        final repo = ApiFocusPreparationRepository(
          h.api,
          h.local,
          h.goals,
          h.tasks,
        );
        final preparation = await repo.load(activity: activity);
        expect(preparation.goalId, goalId);
        expect(preparation.steps.single.id, taskId);
        final plan = FocusSessionPlan(
          preparation: preparation,
          focusMinutes: 25,
          breakMinutes: 5,
          quietNotificationsRequested: false,
        );
        await h.sessions.start(plan);
        final body = jsonDecode(h.server.replayBodies.values.single) as Map;
        expect(body.containsKey('agenda_item_id'), isFalse);
        expect(body['goal_task_id'], task ? taskId : isNull);
        expect(jsonEncode(body), isNot(contains('Texto privado')));
        final decoded = ApiFocusSessions.decodePlan(
          ApiFocusSessions.encodePlan(plan),
        );
        expect(decoded.preparation.activity!.isAgendaItem, isFalse);
        expect(decoded.preparation.activity!.taskId, task ? taskId : isNull);
        await h.sessions.toggleTask(taskId);
        expect(h.sessions.progress().isStepCompleted(taskId), isTrue);
      },
    );
  }
}
