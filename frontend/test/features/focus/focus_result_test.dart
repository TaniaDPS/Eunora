import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';

void main() {
  FocusSessionProgress example() {
    final plan = FocusSessionPlan(
      preparation: FocusPreparation(
        activity: AgendaActivity(
          id: 'ejemplo',
          startsAt: DateTime(2026, 10, 27, 9),
          title: 'Trabajo proyecto',
          category: AgendaCategory.study,
          completed: false,
        ),
        steps: const [
          FocusStep(id: 'p1', title: 'Revisar el borrador'),
          FocusStep(id: 'p2', title: 'Completar el documento'),
          FocusStep(id: 'p3', title: 'Preparar la presentación'),
          FocusStep(id: 'p4', title: 'Enviar a revisión'),
        ],
        suggestedFocusMinutes: 30,
        suggestedBreakMinutes: 10,
      ),
      focusMinutes: 30,
      breakMinutes: 10,
      quietNotificationsRequested: false,
    );
    return FocusSessionProgress(plan);
  }

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('Cuenta solo bloques terminados y acumula tiempo real local', () {
    final progress = example();
    progress.recordFocusBlock(
      elapsed: const Duration(minutes: 30),
      completed: true,
    );
    progress.recordFocusBlock(
      elapsed: const Duration(minutes: 12),
      completed: false,
    );
    expect(progress.completedBlocks, 1);
    expect(progress.focusMinutes, 42);
    expect(progress.stepPercentage, 0);
    progress.toggleStep('p1');
    progress.toggleStep('p2');
    expect(progress.completedSteps, 2);
    expect(progress.stepPercentage, 50);
    expect(progress.currentStepId, 'p3');
    progress.toggleStep('p2');
    expect(progress.completedSteps, 1);
  });

  test('El resumen suma tres bloques completos sin contar los descansos', () {
    final progress = example();
    for (var block = 0; block < 3; block++) {
      progress.recordFocusBlock(
        elapsed: const Duration(minutes: 30),
        completed: true,
      );
    }
    expect(progress.completedBlocks, 3);
    expect(progress.focusMinutes, 90);
    expect(progress.focusDuration, const Duration(minutes: 90));
    // Los descansos no se suman: recordFocusBlock registra solo enfoque.
  });

  testWidgets('02.5 muestra estadísticas y permite marcar tareas', (
    tester,
  ) async {
    viewport(tester);
    final progress = example();
    progress.recordFocusBlock(
      elapsed: const Duration(minutes: 30),
      completed: true,
    );
    progress.recordFocusBlock(
      elapsed: const Duration(minutes: 30),
      completed: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraFocusResultPage(progress: progress, onContinue: (_) {}),
      ),
    );
    await tester.pump();
    expect(find.text('Sesión finalizada'), findsOneWidget);
    expect(find.text('Trabajo proyecto'), findsOneWidget);
    expect(find.text('60 min'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('0 de 4 tareas'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('result_step_p1')));
    await tester.pump();
    expect(find.text('1 de 4 tareas'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('result_step_p2')));
    await tester.pump();
    expect(find.text('2 de 4 tareas'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('result_step_p1')));
    await tester.pump();
    expect(find.text('1 de 4 tareas'), findsOneWidget);
  });

  testWidgets('El banner permanece encima del botón final', (tester) async {
    viewport(tester);
    final progress = example();
    progress.recordFocusBlock(
      elapsed: const Duration(minutes: 30),
      completed: true,
    );
    progress.recordRest(const Duration(minutes: 10));
    progress.toggleStep('p1');
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraFocusResultPage(progress: progress, onContinue: (_) {}),
      ),
    );
    await tester.pump();
    final banner = find.byKey(const ValueKey('result_encouragement_banner'));
    final finish = find.byKey(const ValueKey('result_finish'));
    expect(find.text('Tu progreso en este objetivo'), findsOneWidget);
    expect(find.text('¿Qué lograste en esta sesión?'), findsOneWidget);
    expect(find.byKey(const ValueKey('result_repeat')), findsNothing);
    expect(tester.getSize(banner).height, greaterThanOrEqualTo(96));
    expect(tester.getRect(banner).bottom, lessThan(tester.getRect(finish).top));
    expect(
      tester.getRect(finish).top - tester.getRect(banner).bottom,
      lessThan(24),
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('result_content_scroll')),
        matching: banner,
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Terminar por hoy ejecuta el callback de salida', (tester) async {
    viewport(tester);
    final progress = example();
    var continued = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraFocusResultPage(
          progress: progress,
          onContinue: (_) => continued++,
        ),
      ),
    );
    await tester.pump();

    final continueButton = find.byKey(const ValueKey('result_finish'));
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    // La pantalla programa la continuación al finalizar el frame.
    await tester.pump();

    expect(continued, 1);
  });

  testWidgets('Botón Terminar por hoy selecciona la pestaña Inicio', (
    tester,
  ) async {
    viewport(tester);
    final progress = example();
    int? destination;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraFocusResultPage(
          progress: progress,
          onContinue: (_) {},
          onTabSelected: (tab) => destination = tab,
        ),
      ),
    );
    await tester.pump();

    final finishButton = find.byKey(const ValueKey('result_finish'));
    await tester.ensureVisible(finishButton);
    await tester.tap(finishButton);
    await tester.pump();

    expect(destination, 0);
  });

  test('Las tareas pendientes aparecen antes que las realizadas', () {
    final progress = example();
    progress.toggleStep('p1');
    progress.toggleStep('p2');

    expect(progress.completedSteps, 2);
    expect(progress.currentStepId, 'p3');
    expect(progress.currentStepTitle, 'Preparar la presentación');
    expect(progress.pendingSteps.map((step) => step.id), ['p3', 'p4']);
    expect(progress.completedStepList.map((step) => step.id), ['p1', 'p2']);
    expect(progress.orderedSteps.map((step) => step.id), [
      'p3',
      'p4',
      'p1',
      'p2',
    ]);

    // Desmarcar en el resultado debe devolver la tarea a pendientes.
    progress.toggleStep('p1');
    expect(progress.currentStepId, 'p1');
    expect(progress.orderedSteps.map((step) => step.id), [
      'p1',
      'p3',
      'p4',
      'p2',
    ]);
  });

  testWidgets('La salida del resumen no inicia otro temporizador', (
    tester,
  ) async {
    viewport(tester);
    final progress = example();
    progress.recordFocusBlock(
      elapsed: const Duration(minutes: 30),
      completed: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (homeContext) => Scaffold(
            body: Center(
              child: TextButton(
                key: const ValueKey('open_result'),
                onPressed: () {
                  Navigator.of(homeContext).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => EunoraFocusResultPage(
                        progress: progress,
                        onContinue: (resultContext) {
                          // Simula el flujo real: cerrar Resultado y
                          // regresar a la pantalla de preparación anterior.
                          Navigator.of(resultContext).pop();
                        },
                      ),
                    ),
                  );
                },
                child: const Text('Preparar enfoque'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open_result')));
    await tester.pumpAndSettle();
    expect(find.text('Sesión finalizada'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('result_step_p1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('result_step_p2')));
    await tester.pump();
    expect(find.text('2 de 4 tareas'), findsOneWidget);

    final continueButton = find.byKey(const ValueKey('result_finish'));
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Preparar enfoque'), findsOneWidget);
    expect(find.text('Enfoque en curso'), findsNothing);
    expect(find.byType(EunoraFocusTimerPage), findsNothing);
    expect(progress.completedBlocks, 1);
    expect(progress.focusMinutes, 30);
  });

  testWidgets('Si todas las tareas están realizadas, el reloj lo informa', (
    tester,
  ) async {
    viewport(tester);
    final progress = example();
    for (final step in progress.plan.steps) {
      progress.toggleStep(step.id);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraFocusTimerPage(plan: progress.plan, progress: progress),
      ),
    );
    await tester.pump();
    expect(find.text('Todas las tareas completadas'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('focus_tasks_toggle')));
    await tester.pump();
    expect(find.text('1. Revisar el borrador'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('focus_task_p1')))
          .style
          ?.decoration,
      TextDecoration.lineThrough,
    );
  });
}
