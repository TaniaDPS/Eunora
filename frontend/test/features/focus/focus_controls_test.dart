import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';

void main() {
  Future<void> openPreparation(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          focusPreparationRepository: DemoFocusPreparationRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar actividad'));
    await tester.pumpAndSettle();
    expect(find.text('Preparar enfoque'), findsOneWidget);
  }

  testWidgets('Personalizado aparece sin reemplazar los presets originales', (
    tester,
  ) async {
    await openPreparation(tester);
    await tester.tap(find.bySemanticsLabel('Personalizar duración'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '42');
    await tester.enterText(find.byType(TextFormField).last, '8');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text('Personalizado'), findsOneWidget);
    expect(find.text('42 min +\n8 min de descanso'), findsOneWidget);
    expect(find.text('30 min +\n10 min de descanso'), findsOneWidget);
    // Cambiar de preset y regresar conserva la duración personalizada.
    await tester.tap(find.bySemanticsLabel('Duración Clásico'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Duración Equilibrado'));
    await tester.pump();
    expect(find.text('30 min +\n10 min de descanso'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Duración Personalizado'));
    await tester.pump();
    expect(find.text('42 min +\n8 min de descanso'), findsOneWidget);

    final startButton = find.byKey(const ValueKey('prepare_start_focus'));

    await tester.ensureVisible(startButton);
    await tester.pumpAndSettle();
    await tester.tap(startButton);

    // No usar pumpAndSettle con el temporizador activo.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final screen = tester.widget<EunoraFocusTimerPage>(
      find.byType(EunoraFocusTimerPage),
    );
    expect(screen.plan.focusMinutes, 42);
    expect(screen.plan.breakMinutes, 8);
  });

  testWidgets('Los tiempos personalizados se validan', (tester) async {
    await openPreparation(tester);
    await tester.tap(find.bySemanticsLabel('Personalizar duración'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '0');
    await tester.tap(find.text('Guardar'));
    await tester.pump();
    expect(find.text('Elige entre 1 y 180 minutos'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
  });

  testWidgets('02.3 permite ver más tareas y volver a ocultarlas', (
    tester,
  ) async {
    await openPreparation(tester);
    final startButton = find.byKey(const ValueKey('prepare_start_focus'));
    await tester.ensureVisible(startButton);
    await tester.pumpAndSettle();
    await tester.tap(startButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final toggle = find.byKey(const ValueKey('focus_tasks_toggle'));
    expect(toggle, findsOneWidget);
    expect(find.text('Ver más ⌄'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('2. Completar el documento'), findsOneWidget);

    expect(find.text('Ver menos ⌃'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('2. Completar el documento'), findsNothing);
    expect(find.byKey(const ValueKey('focus_tasks_toggle')), findsOneWidget);
  });
}
