import 'package:eunora/features/focus/focus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> openPreparation(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraPrepareFocusPage(
          repository: DemoFocusPreparationRepository(),
          selectedActivity: null,
          eligibleActivities: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> customize(WidgetTester tester, int focus, int rest) async {
    await tester.tap(find.bySemanticsLabel('Personalizar duración'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '$focus');
    await tester.enterText(find.byType(TextFormField).last, '$rest');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
  }

  testWidgets('La duración a medida aparece sin alterar los 3 presets', (
    tester,
  ) async {
    await openPreparation(tester);
    expect(find.text('Personalizado'), findsNothing);

    await customize(tester, 42, 8);

    expect(find.text('Personalizado'), findsOneWidget);
    expect(find.text('42 min + 8 min de descanso'), findsOneWidget);
    expect(find.text('25 min + 5 min de descanso'), findsOneWidget);
    expect(find.text('30 min + 10 min de descanso'), findsOneWidget);
    expect(find.text('45 min + 15 min de descanso'), findsOneWidget);
    // La sugerencia de Eunora sigue siendo independiente.
    expect(
      find.text(
        'Sugerencia orientativa: 30 min de enfoque + 10 min de descanso',
      ),
      findsOneWidget,
    );

    await tester.tap(find.bySemanticsLabel('Duración Clásico'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Duración Personalizado'));
    await tester.pump();

    await tester.tap(find.text('Iniciar enfoque'));
    // El reloj activa un ticker; no usar pumpAndSettle aquí.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final timer = tester.widget<EunoraFocusTimerPage>(
      find.byType(EunoraFocusTimerPage),
    );
    expect(timer.plan.focusMinutes, 42);
    expect(timer.plan.breakMinutes, 8);
  });

  testWidgets('Personalizar de nuevo actualiza solo la cuarta opción', (
    tester,
  ) async {
    await openPreparation(tester);
    await customize(tester, 42, 8);
    await customize(tester, 18, 3);

    expect(find.text('18 min + 3 min de descanso'), findsOneWidget);
    expect(find.text('42 min + 8 min de descanso'), findsNothing);
    expect(find.text('30 min + 10 min de descanso'), findsOneWidget);
    expect(
      find.text(
        'Sugerencia orientativa: 30 min de enfoque + 10 min de descanso',
      ),
      findsOneWidget,
    );
  });
}
