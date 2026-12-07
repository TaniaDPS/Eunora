import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/focus/data/demo/demo_focus_preparation_repository.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';

void main() {
  testWidgets('Inicio → Enfoque → Preparar → 02.3 → pausa → salida', (
    tester,
  ) async {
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
    await tester.ensureVisible(find.text('Iniciar enfoque'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Iniciar enfoque'));
    // Hay un ticker activo: usar pump(), NO pumpAndSettle() durante el conteo.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Enfoque en curso'), findsOneWidget);
    expect(find.text('Trabajo proyecto'), findsWidgets);
    expect(find.text('Revisar el borrador'), findsOneWidget);
    expect(find.text('Pausar sesión'), findsOneWidget);

    await tester.ensureVisible(find.text('Pausar sesión'));
    await tester.pump();
    await tester.tap(find.text('Pausar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Reanudar sesión'), findsOneWidget);
    await tester.tap(find.text('Finalizar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('¿Finalizar sesión?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Finalizar'));
    await tester.pumpAndSettle();
    expect(find.text('Sesión finalizada'), findsOneWidget);
    expect(
      find.text('0'),
      findsWidgets,
    ); // Sin bloques completos si termina antes.
    await tester.tap(find.byKey(const ValueKey('result_finish')));
    await tester.pumpAndSettle();
    expect(find.text('¿En qué quieres enfocarte?'), findsNothing);
    expect(find.byKey(const ValueKey('nav_tab_0')), findsOneWidget);
  });
}
