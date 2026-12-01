import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Lienzo de Enfoque mantiene proporciones en telefono alto', (
    tester,
  ) async {
    viewport(tester, const Size(360, 1000));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FocusCanvasViewport(
            designHeight: 800,
            child: ColoredBox(key: ValueKey('canvas'), color: Colors.blue),
          ),
        ),
      ),
    );
    await tester.pump();
    final canvas = find.byKey(const ValueKey('canvas'));
    final height =
        tester.getBottomLeft(canvas).dy - tester.getTopLeft(canvas).dy;
    expect(height, closeTo(800, 0.1));
  });

  testWidgets('En pantalla angosta conserva proporcion y permite desplazar', (
    tester,
  ) async {
    viewport(tester, const Size(320, 600));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FocusCanvasViewport(
            designHeight: 800,
            child: ColoredBox(key: ValueKey('canvas'), color: Colors.green),
          ),
        ),
      ),
    );
    await tester.pump();
    final canvas = find.byKey(const ValueKey('canvas'));
    final height =
        tester.getBottomLeft(canvas).dy - tester.getTopLeft(canvas).dy;
    expect(height, closeTo(800 * 320 / 360, 0.1));
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.maxScrollExtent, greaterThan(0));
  });

  testWidgets('Fila objetivo + tarea larga mantiene boton interactivo', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    var toggled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 308,
              height: 90,
              child: FocusActivityTaskSection(
                activityTitle:
                    'Preparar el informe final de la actividad extensa '
                    'que tiene un titulo largo en Eunora',
                currentTaskRow: FocusCurrentTaskRow(
                  title:
                      'Revisar los anexos y el informe de la presentación final '
                      'con varias revisiones',
                  expanded: false,
                  showToggle: true,
                  onToggle: () => toggled = true,
                  toggleKey: const ValueKey('regression_more'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('regression_more')));
    expect(toggled, isTrue);
  });

  testWidgets('Android Back en 02.5 sigue salida Terminar por hoy', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    final plan = FocusSessionPlan(
      preparation: FocusPreparation(
        activity: null,
        steps: <FocusStep>[],
        suggestedFocusMinutes: 25,
        suggestedBreakMinutes: 5,
      ),
      focusMinutes: 25,
      breakMinutes: 5,
      quietNotificationsRequested: false,
    );
    var chosenTab = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraFocusResultPage(
          progress: FocusSessionProgress(plan),
          onContinue: (_) {},
          onTabSelected: (index) => chosenTab = index,
        ),
      ),
    );
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    expect(chosenTab, 1);
  });

  testWidgets('Preparacion refresca tareas al cerrar una ruta de sesion', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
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
    await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar esta tarea'));
    await tester.pumpAndSettle();
    expect(find.text('4 pendientes · 0 completadas'), findsOneWidget);
    await tester.ensureVisible(find.text('Iniciar enfoque'));
    await tester.tap(find.text('Iniciar enfoque'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    store.setCompleted('demo-proyecto', 'paso-borrador', true);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('¿Salir de la sesión?'), findsOneWidget);
    await tester.tap(find.text('Salir'));
    await tester.pumpAndSettle();
    expect(find.text('3 pendientes · 1 completada'), findsOneWidget);
  });
}
