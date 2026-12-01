import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';

void main() {
  FocusSessionPlan makePlan({int breakMinutes = 10}) => FocusSessionPlan(
    preparation: FocusPreparation(
      activity: AgendaActivity(
        id: 'tarea-abc',
        startsAt: DateTime(2026, 10, 26, 9),
        title: 'Trabajo proyecto',
        category: AgendaCategory.study,
        completed: false,
      ),
      steps: const [
        FocusStep(id: '1', title: 'Revisar el borrador'),
        FocusStep(id: '2', title: 'Preparar la presentación'),
      ],
      suggestedFocusMinutes: 25,
      suggestedBreakMinutes: 5,
    ),
    focusMinutes: 25,
    breakMinutes: breakMinutes,
    message: 'Hoy daré un paso',
    quietNotificationsRequested: false,
  );

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('El mismo controlador permite medir descanso y pausa', () {
    final plan = makePlan();
    final controller = FocusTimerController(plan, duration: plan.breakDuration);
    expect(controller.clockLabel, '10:00');
    controller.pause();
    expect(controller.paused, true);
    controller.resume();
    expect(controller.running, true);
    controller.dispose();
  });

  testWidgets('02.4 muestra objetivo, duración y tareas expandibles', (
    tester,
  ) async {
    viewport(tester);
    await tester.pumpWidget(
      MaterialApp(home: EunoraFocusBreakPage(plan: makePlan())),
    );
    await tester.pump();
    expect(find.text('Descanso entre bloques'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    expect(find.text('Trabajo proyecto'), findsOneWidget);
    expect(find.text('“Hoy daré un paso”'), findsOneWidget);
    expect(find.text('Pausar descanso'), findsOneWidget);

    final toggle = find.byKey(const ValueKey('break_tasks_toggle'));
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('2. Preparar la presentación'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('2. Preparar la presentación'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('break_pause_toggle')));
    await tester.pump();
    expect(find.text('Reanudar descanso'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('break_pause_toggle')));
    await tester.pump();
    expect(find.text('Pausar descanso'), findsOneWidget);
  });

  testWidgets('Saltar descanso devuelve nextBlock a la pantalla anterior', (
    tester,
  ) async {
    viewport(tester);
    FocusBreakResult? response;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  response = await Navigator.of(context).push<FocusBreakResult>(
                    MaterialPageRoute(
                      builder: (_) => EunoraFocusBreakPage(plan: makePlan()),
                    ),
                  );
                },
                child: const Text('Abrir descanso'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir descanso'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const ValueKey('break_skip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(response, FocusBreakResult.nextBlock);
    expect(find.text('Abrir descanso'), findsOneWidget);
  });

  testWidgets(
    'Descanso terminado espera una decisión, sin iniciar otro bloque',
    (tester) async {
      viewport(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraFocusBreakPage(
            plan: makePlan(breakMinutes: 1),
            debugBreakDuration: const Duration(milliseconds: 100),
          ),
        ),
      );

      // Reloj real acortado únicamente para esta prueba.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 450));
      });
      // Ejecutar el tick periódico en el reloj de pruebas.
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Descanso entre bloques'), findsOneWidget);
      expect(find.text('Otro bloque'), findsOneWidget);
      expect(find.text('Ver resumen'), findsOneWidget);
      expect(
        find.text(
          'Descanso terminado. ¿Quieres realizar otro bloque de enfoque?',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('break_skip')), findsNothing);

      // El fin del descanso no navega automáticamente, aunque pasen más frames.
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Descanso entre bloques'), findsOneWidget);
    },
  );

  testWidgets('Tras completar descanso, la persona elige siguiente bloque', (
    tester,
  ) async {
    viewport(tester);
    FocusBreakResult? response;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                response = await Navigator.of(context).push<FocusBreakResult>(
                  MaterialPageRoute(
                    builder: (_) => EunoraFocusBreakPage(
                      plan: makePlan(breakMinutes: 1),
                      debugBreakDuration: const Duration(milliseconds: 100),
                    ),
                  ),
                );
              },
              child: const Text('Abrir descanso'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir descanso'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 450));
    });
    // Ejecutar el tick periódico en el reloj de pruebas.
    await tester.pump(const Duration(milliseconds: 300));

    expect(response, isNull);
    await tester.tap(find.byKey(const ValueKey('break_pause_toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(response, FocusBreakResult.nextBlock);
  });

  testWidgets(
    'Tras completar descanso, Ver resumen finaliza sin nuevo enfoque',
    (tester) async {
      viewport(tester);
      FocusBreakResult? response;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  response = await Navigator.of(context).push<FocusBreakResult>(
                    MaterialPageRoute(
                      builder: (_) => EunoraFocusBreakPage(
                        plan: makePlan(breakMinutes: 1),
                        debugBreakDuration: const Duration(milliseconds: 100),
                      ),
                    ),
                  );
                },
                child: const Text('Abrir descanso'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir descanso'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 450));
      });
      // Ejecutar el tick periódico en el reloj de pruebas.
      await tester.pump(const Duration(milliseconds: 300));

      expect(response, isNull);
      await tester.tap(find.byKey(const ValueKey('break_finish')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(response, FocusBreakResult.finish);
    },
  );

  testWidgets('Terminar por hoy pide confirmación y devuelve finish', (
    tester,
  ) async {
    viewport(tester);
    FocusBreakResult? response;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                response = await Navigator.of(context).push<FocusBreakResult>(
                  MaterialPageRoute(
                    builder: (_) => EunoraFocusBreakPage(plan: makePlan()),
                  ),
                );
              },
              child: const Text('Abrir descanso'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir descanso'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const ValueKey('break_finish')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('¿Terminar por hoy?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Terminar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(response, FocusBreakResult.finish);
    expect(find.text('Abrir descanso'), findsOneWidget);
  });

  testWidgets(
    'Cancelar Terminar por hoy reanuda descanso que estaba corriendo',
    (tester) async {
      viewport(tester);
      await tester.pumpWidget(
        MaterialApp(home: EunoraFocusBreakPage(plan: makePlan())),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('break_finish')));
      await tester.pump();
      expect(find.text('¿Terminar por hoy?'), findsOneWidget);
      await tester.tap(find.text('Seguir aquí'));
      await tester.pump();
      expect(find.text('Pausar descanso'), findsOneWidget);
    },
  );

  testWidgets('Descanso conserva completadas y prioriza pendientes', (
    tester,
  ) async {
    viewport(tester);
    final plan = makePlan();
    final progress = FocusSessionProgress(plan);
    progress.toggleStep('1');
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraFocusBreakPage(plan: plan, progress: progress),
      ),
    );
    await tester.pump();
    expect(find.text('Preparar la presentación'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('break_tasks_toggle')));
    await tester.pump();
    expect(find.text('1. Preparar la presentación'), findsOneWidget);
    final done = tester.widget<Text>(
      find.byKey(const ValueKey('focus_task_1')),
    );
    expect(done.style?.decoration, TextDecoration.lineThrough);
  });
}
