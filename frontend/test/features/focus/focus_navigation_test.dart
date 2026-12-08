import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';
import 'package:eunora/app/eunora_shell.dart';
import 'package:eunora/features/focus/pages/focus_page.dart';
import 'package:eunora/features/focus/widgets/focus_activity_tile.dart';
import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_product_p06_test.dart'
    show ProductHarness, ProductServer;

class _ServerSuggestionRepository extends EmptyMessagesInterventionsRepository {
  int deliveryReads = 0;
  @override
  bool get usesServerInterventions => true;
  @override
  Future<List<EunoraIntervention>> loadDeliverableInterventions() async {
    deliveryReads++;
    return const [];
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void setDesignViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    'the shell does not mount or poll the in-app intervention alert',
    (tester) async {
      setDesignViewport(tester);
      final repository = _ServerSuggestionRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraShell(
            dependencies: AppDependencies(
              homeRepository: DemoHomeRepository(),
              messagesInterventionsRepository: repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      expect(find.byKey(const Key('intervention-inbox-open')), findsNothing);
      expect(repository.deliveryReads, 0);
    },
  );

  testWidgets('Inicio -> Enfoque -> Inicio con navegación inferior', (
    tester,
  ) async {
    setDesignViewport(tester);
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(homeRepository: DemoHomeRepository()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mi agenda de hoy'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
    await tester.pumpAndSettle();
    expect(find.text('¿En qué quieres enfocarte?'), findsOneWidget);
    expect(find.text('Trabajo proyecto'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav_tab_0')));
    await tester.pumpAndSettle();
    expect(find.text('Mi agenda de hoy'), findsOneWidget);
  });

  testWidgets('Flecha superior vuelve de Enfoque a Inicio', (tester) async {
    setDesignViewport(tester);
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(homeRepository: DemoHomeRepository()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Volver a Inicio'));
    await tester.pumpAndSettle();
    expect(find.text('Mi agenda de hoy'), findsOneWidget);
  });

  testWidgets(
    'Enfoque crea y edita objetivos con el repositorio API compartido y refresca al volver',
    (tester) async {
      setDesignViewport(tester);
      final h = ProductHarness(ProductServer());
      await h.api.sessions.connect();
      await h.goals.saveGoal(
        const EunoraGoal(
          id: 'initial-draft',
          title: 'Proyecto inicial',
          category: GoalCategory.study,
          duration: GoalDuration.noDate,
          steps: [GoalStep(id: 'initial-step', title: 'Tarea inicial')],
        ),
      );
      final initial = (await h.goals.loadGoals()).single;
      final messages = EmptyMessagesInterventionsRepository();
      await messages.saveMessage(
        const EunoraMessage(
          id: 'support-test',
          text: 'Avanzar a mi ritmo',
          triggers: {EunoraMessageTrigger.home},
          active: true,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraShell(
            dependencies: AppDependencies(
              api: h.api,
              homeRepository: EmptyHomeRepository(),
              goalsRepository: h.goals,
              messagesInterventionsRepository: messages,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.pumpAndSettle();
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        // Las etiquetas del lienzo de Enfoque tienen el InkWell encima.
        await tester.tapAt(tester.getCenter(finder));
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('nav_tab_1')));
      final focus = tester.widget<EunoraFocusPage>(
        find.byType(EunoraFocusPage),
      );
      expect(focus.goalsRepository, same(h.goals));
      await tap(find.text('Elegir otro objetivo o actividad'));
      final taskTile = find.widgetWithText(FocusActivityTile, 'Tarea inicial');
      final goalTile = find.widgetWithText(
        FocusActivityTile,
        'Proyecto inicial',
      );
      expect(taskTile, findsNothing);
      expect(goalTile, findsOneWidget);
      expect(
        tester.widget<FocusActivityTile>(goalTile).activity.goalId,
        initial.id,
      );
      expect(
        tester.widget<FocusActivityTile>(goalTile).activity.taskId,
        isNull,
      );
      await tap(goalTile);
      await tap(find.byKey(const ValueKey('focus_picker_confirm')));
      expect(find.text('Proyecto inicial'), findsOneWidget);

      await tap(find.text('Crear un nuevo objetivo'));
      expect(
        tester
            .widget<EunoraGoalEditorPage>(find.byType(EunoraGoalEditorPage))
            .repository,
        same(h.goals),
      );
      expect(find.byKey(const ValueKey('goal_link_message')), findsNothing);
      expect(find.text('Agregar o vincular mensaje'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('goal_title_field')),
        'Objetivo nuevo',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('goal_message_field')),
      );
      await tap(find.byKey(const ValueKey('goal_message_field')));
      await tap(find.byKey(const ValueKey('goal_support_support-test')));
      await tap(find.byKey(const ValueKey('goal_save')));
      expect(find.byType(EunoraFocusPage), findsOneWidget);
      expect(find.text('0 de 2 objetivos completados'), findsOneWidget);
      await tap(find.text('Elegir otro objetivo o actividad'));
      await tap(
        find.descendant(
          of: find.byKey(const ValueKey('eunora_selection_page')),
          matching: find.text('Objetivo nuevo'),
        ),
      );
      await tap(find.byKey(const ValueKey('focus_picker_confirm')));
      expect(find.text('Objetivo nuevo'), findsOneWidget);
      final created = (await h.goals.loadGoals()).firstWhere(
        (g) => g.title == 'Objetivo nuevo',
      );
      expect(created.supportMessage, 'Avanzar a mi ritmo');
      expect(created.supportMessageId, 'support-test');

      await tap(find.text('Ver objetivos ›'));
      expect(
        tester
            .widget<EunoraAnalyticsGoalsPage>(
              find.byType(EunoraAnalyticsGoalsPage),
            )
            .repository,
        same(h.goals),
      );
      await tap(find.byKey(ValueKey('goal_edit_${created.id}')));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('goal_message_field')),
          matching: find.text('Avanzar a mi ritmo'),
        ),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('goal_title_field')),
        'Objetivo actualizado',
      );
      await tap(find.byKey(const ValueKey('goal_save')));
      await tap(find.byKey(const ValueKey('goals_back')));
      expect(find.text('Objetivo actualizado'), findsOneWidget);
      expect(
        (await h.goals.loadGoal(created.id))!.supportMessage,
        'Avanzar a mi ritmo',
      );
      expect(h.server.goals, hasLength(2));
      expect(
        h.server.requests.any(
          (r) => r.method == 'POST' && r.url.path.endsWith('/goals'),
        ),
        isTrue,
      );

      await tap(find.text('Ver objetivos ›'));
      await tap(find.byKey(const ValueKey('nav_tab_2')));
      expect(find.byType(EunoraAnalyticsGoalsPage), findsNothing);
      expect(find.byType(EunoraFocusPage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
