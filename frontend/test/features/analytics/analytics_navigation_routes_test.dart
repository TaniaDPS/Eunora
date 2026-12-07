import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:eunora/features/analytics/analytics.dart';
import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/habits/habits.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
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

  testWidgets('03.6 Mis mensajes abre 03.12 y Crear mensaje abre 03.13', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      seedDemo: true,
    );
    final messages = DemoMessagesInterventionsRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsProgressPage(
          repository: DemoProgressRepository(),
          goalsRepository: goals,
          homeRepository: DemoHomeRepository(),
          messagesInterventionsRepository: messages,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final viewAll = find.byKey(const ValueKey('progress_all_messages'));
    await tester.ensureVisible(viewAll);
    await tester.tap(viewAll);
    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsMessagesPage), findsOneWidget);
    expect(find.text('Mis mensajes'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('messages_create')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsMessageEditorPage), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('message_text')),
      'Puedo avanzar paso a paso.',
    );
    final save = find.byKey(const ValueKey('message_save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsMessageEditorPage), findsNothing);
    expect(find.byType(EunoraAnalyticsMessagesPage), findsOneWidget);
    expect(find.text('Puedo avanzar paso a paso.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('03.6 Intervenciones abre 03.14 y cada registro abre 03.15', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      seedDemo: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsProgressPage(
          repository: DemoProgressRepository(),
          goalsRepository: goals,
          homeRepository: DemoHomeRepository(),
          messagesInterventionsRepository:
              DemoMessagesInterventionsRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('progress_all_interventions')),
      findsNothing,
    );
    final viewAll = find.byKey(const ValueKey('progress_interventions'));
    await tester.ensureVisible(viewAll);
    await tester.tap(viewAll);
    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsInterventionsPage), findsOneWidget);
    expect(find.text('Pausas e intervenciones'), findsOneWidget);

    final firstIntervention = find.byKey(
      const ValueKey('intervention_card_intervention-1'),
    );
    await tester.ensureVisible(firstIntervention);
    await tester.tap(firstIntervention);
    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsInterventionDetailPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('intervention_detail_back')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsInterventionsPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsProgressPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('03.10 Mis hábitos abre 03.11 Agregar hábito', (tester) async {
    viewport(tester, const Size(360, 800));
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      seedDemo: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraMisHabitosPage(
          repository: DemoHabitRepository(),
          goalsRepository: goals,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final addHabit = find.byKey(const ValueKey('habit_add'));
    await tester.ensureVisible(addHabit);
    await tester.tap(addHabit);
    await tester.pumpAndSettle();

    expect(find.byType(EunoraAgregarHabitoPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'La barra inferior cierra rutas secundarias antes de cambiar de sección',
    (tester) async {
      viewport(tester, const Size(360, 800));
      final store = InMemoryFocusTaskCompletionStore();
      final goals = SharedGoalsRepository(
        taskCompletionStore: store,
        seedDemo: true,
      );
      final habits = DemoHabitRepository();
      final home = DemoHomeRepository(
        goalsRepository: goals,
        habitRepository: habits,
      );
      final dependencies = AppDependencies(
        homeRepository: home,
        goalsRepository: goals,
        habitRepository: habits,
        taskCompletionStore: store,
        analyticsRepository: DemoAnalyticsRepository(),
        progressRepository: DemoProgressRepository(),
        messagesInterventionsRepository: DemoMessagesInterventionsRepository(),
      );

      await tester.pumpWidget(EunoraApp(dependencies: dependencies));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav_tab_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('analytics_tab_progreso')));
      await tester.pumpAndSettle();

      final viewAll = find.byKey(const ValueKey('progress_all_messages'));
      await tester.ensureVisible(viewAll);
      await tester.tap(viewAll);
      await tester.pumpAndSettle();
      expect(find.byType(EunoraAnalyticsMessagesPage), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nav_tab_0')));
      await tester.pumpAndSettle();
      expect(find.text('Hola, Alex'), findsOneWidget);
      expect(find.byType(EunoraAnalyticsMessagesPage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('ANA01: secciones hermanas y Atrás regresa a Inicio', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          analyticsRepository: DemoAnalyticsRepository(),
          progressRepository: DemoProgressRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav_tab_2')));
    await tester.pumpAndSettle();
    for (final key in [
      'analytics_tab_tiempos',
      'times_tab_bienestar',
      'wellbeing_tab_progreso',
      'progress_tab_resumen',
      'analytics_tab_progreso',
    ]) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }
    expect(find.byType(EunoraAnalyticsProgressPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsProgressPage), findsNothing);
    expect(
      find.byKey(const ValueKey('home_metric_focus_total')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
