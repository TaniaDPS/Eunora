import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/focus/data/demo/demo_focus_preparation_repository.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';

void main() {
  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Inicio → 02.1 → 02.2 → 02.1 → Inicio', (tester) async {
    setViewport(tester);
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
    await tester.tap(find.text('Usar esta tarea'));
    await tester.pumpAndSettle();
    expect(find.text('Preparar enfoque'), findsOneWidget);
    expect(find.text('Trabajo proyecto'), findsOneWidget);
    expect(find.text('Revisar el borrador'), findsOneWidget);
    expect(find.text('25 min + 5 min de descanso'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Volver a Elegir actividad'));
    await tester.pumpAndSettle();
    expect(find.text('¿En qué quieres enfocarte?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav_tab_0')));
    await tester.pumpAndSettle();
    expect(find.text('Mi agenda de hoy'), findsOneWidget);
  });

  testWidgets('Cambiar objetivo no arrastra tareas de otro objetivo', (
    tester,
  ) async {
    setViewport(tester);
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
    await tester.tap(find.text('Usar esta tarea'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Cambiar objetivo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reunión de equipo').last);
    await tester.pumpAndSettle();
    expect(find.text('Reunión de equipo'), findsOneWidget);
    expect(find.text('Revisar el borrador'), findsNothing);
    expect(
      find.text('No hay tareas registradas para esta sesión.'),
      findsOneWidget,
    );
  });
}
