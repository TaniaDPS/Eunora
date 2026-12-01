import 'package:eunora/features/focus/focus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _longTask =
    'Revisar todos los anexos del informe de entrega, confirmar las '
    'observaciones pendientes y registrar los ajustes acordados con el equipo';

FocusSessionProgress _progress(List<FocusStep> steps) {
  final plan = FocusSessionPlan(
    preparation: FocusPreparation(
      activity: null,
      steps: steps,
      suggestedFocusMinutes: 25,
      suggestedBreakMinutes: 5,
    ),
    focusMinutes: 25,
    breakMinutes: 5,
    quietNotificationsRequested: false,
  );
  return FocusSessionProgress(plan);
}

Widget _testApp(
  FocusSessionProgress progress, {
  double scale = 1.6,
  double listHeight = 230,
}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 220,
        height: listHeight,
        child: FocusTaskList(progress: progress),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'Texto largo y escala 1.6 aumentan la fila sin superponer tareas',
    (tester) async {
      final progress = _progress(const [
        FocusStep(id: 'larga', title: _longTask),
        FocusStep(id: 'corta', title: 'Revisar correo'),
      ]);
      await tester.pumpWidget(_testApp(progress, listHeight: 480));
      await tester.pump();

      final longText = find.byKey(const ValueKey('focus_task_larga'));
      final shortText = find.byKey(const ValueKey('focus_task_corta'));
      expect(longText, findsOneWidget);
      expect(shortText, findsOneWidget);
      // El texto debe envolver varias líneas, no quedar cortado a 19/24 px.
      expect(tester.getSize(longText).height, greaterThan(40));
      expect(
        tester.getBottomLeft(longText).dy,
        lessThan(tester.getTopLeft(shortText).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('La lista permite marcar y desmarcar una tarea', (tester) async {
    final progress = _progress(const [
      FocusStep(id: 'tarea', title: 'Preparar el informe'),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: SizedBox(
              width: 220,
              height: 230,
              child: FocusTaskList(
                progress: progress,
                shrinkWrap: true,
                onToggleStep: (id) => setState(() => progress.toggleStep(id)),
              ),
            ),
          ),
        ),
      ),
    );

    final row = find.byKey(const ValueKey('focus_task_row_tarea'));
    await tester.tap(row);
    await tester.pump();
    expect(progress.isStepCompleted('tarea'), isTrue);
    var task = tester.widget<Text>(
      find.byKey(const ValueKey('focus_task_tarea')),
    );
    expect(task.style?.decoration, TextDecoration.lineThrough);

    await tester.tap(row);
    await tester.pump();
    expect(progress.isStepCompleted('tarea'), isFalse);
    task = tester.widget<Text>(find.byKey(const ValueKey('focus_task_tarea')));
    expect(task.style?.decoration, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lista larga conserva scroll y tachado de tareas completadas', (
    tester,
  ) async {
    final progress = _progress([
      for (var index = 0; index < 12; index++)
        FocusStep(id: 't$index', title: '$index: $_longTask'),
    ]);
    progress.toggleStep('t11');
    await tester.pumpWidget(_testApp(progress));
    await tester.pump();

    final scrollable = find.byType(Scrollable).first;
    expect(
      tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
      greaterThan(0),
    );
    // ListView.builder crea las filas a medida que aparecen. Desplazamos
    // el contenido hasta que se materialice la última tarea completada.
    final completedFinder = find.byKey(const ValueKey('focus_task_t11'));
    await tester.scrollUntilVisible(
      completedFinder,
      110,
      scrollable: scrollable,
      maxScrolls: 100,
    );
    await tester.pump();
    expect(completedFinder, findsOneWidget);
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );
    final completed = tester.widget<Text>(completedFinder);
    expect(completed.style?.decoration, TextDecoration.lineThrough);
    expect(tester.takeException(), isNull);
  });
}
