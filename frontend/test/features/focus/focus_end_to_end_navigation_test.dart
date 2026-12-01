import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';

/// Real widget-navigation regression coverage for 02.1 -> 02.2 -> 02.3 -> 02.5.
/// Uses the same repositories and shared task store as the demo application.
/// Does not fake completion by writing to the store while the timer is open.
void main() {
  void useDesignViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<InMemoryFocusTaskCompletionStore> launchDemoApp(
    WidgetTester tester,
  ) async {
    useDesignViewport(tester);
    final store = InMemoryFocusTaskCompletionStore();
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          focusPreparationRepository: DemoFocusPreparationRepository(),
          taskCompletionStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return store;
  }

  // Algunas salidas usan PopScope + addPostFrameCallback y luego una
  // transicion de MaterialPageRoute. No basta esperar un unico frame fijo:
  // el widget anterior puede seguir montado durante la animacion de salida.
  // Esperamos como maximo 3 s de tiempo simulado; si la ruta no desaparece,
  // la prueba falla y evidencia un problema real de navegacion.
  Future<void> waitUntilPageIsGone(WidgetTester tester, Type pageType) async {
    final finder = find.byType(pageType);
    for (
      var attempt = 0;
      attempt < 30 && finder.evaluate().isNotEmpty;
      attempt++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      finder,
      findsNothing,
      reason: '$pageType permanecio visible tras esperar la salida de la ruta.',
    );
  }

  Future<void> openProjectPreparation(
    WidgetTester tester, {
    bool fromHome = false,
  }) async {
    if (fromHome) {
      await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
      await tester.pumpAndSettle();
    }
    expect(find.text('¿En qué quieres enfocarte?'), findsOneWidget);
    await tester.tap(find.text('Usar esta tarea'));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraPrepareFocusPage), findsOneWidget);
  }

  Future<void> startTimer(WidgetTester tester) async {
    final start = find.byKey(const ValueKey('prepare_start_focus'));
    await tester.ensureVisible(start);
    await tester.pump();
    await tester.tap(start);
    // Do not pumpAndSettle while a running periodic timer is alive.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(EunoraFocusTimerPage), findsOneWidget);
    expect(find.text('Enfoque en curso'), findsOneWidget);
  }

  Future<void> openResultByFinishingEarly(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Finalizar sesión'));
    await tester.tap(find.text('Finalizar sesión'));
    await tester.pump();
    expect(find.text('¿Finalizar sesión?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Finalizar'));
    await waitUntilPageIsGone(tester, EunoraFocusTimerPage);
    expect(find.byType(EunoraFocusResultPage), findsOneWidget);
    expect(find.text('Sesión finalizada'), findsOneWidget);
  }

  Future<void> markFirstTaskOnResult(WidgetTester tester) async {
    expect(find.text('0 de 4 tareas'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('result_step_paso-borrador')));
    await tester.pump();
    expect(find.text('1 de 4 tareas'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
  }

  Future<void> expectBackAtFocusHome(WidgetTester tester) async {
    await waitUntilPageIsGone(tester, EunoraFocusResultPage);
    await waitUntilPageIsGone(tester, EunoraFocusTimerPage);
    await waitUntilPageIsGone(tester, EunoraPrepareFocusPage);
    expect(find.text('¿En qué quieres enfocarte?'), findsOneWidget);
  }

  for (final leaveUsingAndroidBack in <bool>[true, false]) {
    testWidgets(
      leaveUsingAndroidBack
          ? '02.5: tarea completada persiste tras Atrás de Android'
          : '02.5: tarea completada persiste tras Terminar por hoy',
      (tester) async {
        final store = await launchDemoApp(tester);
        await openProjectPreparation(tester, fromHome: true);
        expect(find.text('4 pendientes · 0 completadas'), findsOneWidget);

        await startTimer(tester);
        await openResultByFinishingEarly(tester);
        await markFirstTaskOnResult(tester);
        expect(store.isCompleted('demo-proyecto', 'paso-borrador'), isTrue);

        if (leaveUsingAndroidBack) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byKey(const ValueKey('result_finish')));
        }
        await expectBackAtFocusHome(tester);

        // A new preparation of the same activity must read the shared store.
        await openProjectPreparation(tester);
        expect(find.text('3 pendientes · 1 completada'), findsOneWidget);
        final doneLabel = tester.widget<Text>(
          find.byKey(const ValueKey('prepare_step_paso-borrador')),
        );
        expect(doneLabel.style?.decoration, TextDecoration.lineThrough);
        expect(store.isCompleted('demo-proyecto', 'paso-borrador'), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('02.5 -> Continuar vuelve a preparación y mantiene tareas', (
    tester,
  ) async {
    final store = await launchDemoApp(tester);
    await openProjectPreparation(tester, fromHome: true);
    await startTimer(tester);
    await openResultByFinishingEarly(tester);
    await markFirstTaskOnResult(tester);

    await tester.tap(find.byKey(const ValueKey('result_continue')));
    await waitUntilPageIsGone(tester, EunoraFocusResultPage);
    expect(find.byType(EunoraPrepareFocusPage), findsOneWidget);
    expect(find.byType(EunoraFocusTimerPage), findsNothing);
    expect(find.text('3 pendientes · 1 completada'), findsOneWidget);
    expect(store.isCompleted('demo-proyecto', 'paso-borrador'), isTrue);

    // The user must explicitly start the next block after reviewing duration.
    await startTimer(tester);
    await openResultByFinishingEarly(tester);
    expect(find.text('1 de 4 tareas'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.byType(EunoraFocusResultPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('result_finish')));
    await expectBackAtFocusHome(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('02.3 permite marcar tareas y conserva el estado compartido', (
    tester,
  ) async {
    final store = await launchDemoApp(tester);
    await openProjectPreparation(tester, fromHome: true);
    await startTimer(tester);

    final toggle = find.byKey(const ValueKey('focus_tasks_toggle'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();

    final task = find.byKey(const ValueKey('focus_task_row_paso-borrador'));
    await tester.ensureVisible(task);
    await tester.tap(task);
    await tester.pump();
    expect(store.isCompleted('demo-proyecto', 'paso-borrador'), isTrue);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('¿Salir de la sesión?'), findsOneWidget);
    await tester.tap(find.text('Salir'));
    await waitUntilPageIsGone(tester, EunoraFocusTimerPage);
    expect(find.byType(EunoraPrepareFocusPage), findsOneWidget);
    expect(find.text('3 pendientes · 1 completada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android Back in 02.3 asks confirmation before leaving', (
    tester,
  ) async {
    await launchDemoApp(tester);
    await openProjectPreparation(tester, fromHome: true);
    await startTimer(tester);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('¿Salir de la sesión?'), findsOneWidget);
    await tester.tap(find.text('Seguir aquí'));
    await tester.pump();
    expect(find.byType(EunoraFocusTimerPage), findsOneWidget);

    // A confirmed exit must return to 02.2, with no timer or result route.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('¿Salir de la sesión?'), findsOneWidget);
    await tester.tap(find.text('Salir'));
    await waitUntilPageIsGone(tester, EunoraFocusTimerPage);
    expect(find.byType(EunoraPrepareFocusPage), findsOneWidget);
    expect(find.byType(EunoraFocusResultPage), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
