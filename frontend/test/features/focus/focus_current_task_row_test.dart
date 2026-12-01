import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/focus/focus.dart';

void main() {
  const toggleKey = ValueKey('focus_tasks_toggle');

  Future<void> showRow(WidgetTester tester, String task) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 308,
              height: 38,
              child: FocusCurrentTaskRow(
                title: task,
                expanded: false,
                showToggle: true,
                onToggle: () {},
                toggleKey: toggleKey,
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('Ver más queda después del título sin taparlo', (tester) async {
    const task = 'Preparar la presentación';
    await showRow(tester, task);
    final taskRect = tester.getRect(find.text(task));
    final buttonRect = tester.getRect(find.byKey(toggleKey));
    expect(taskRect.right, lessThan(buttonRect.left));
  });

  testWidgets('El botón se desplaza según el largo del nombre', (tester) async {
    await showRow(tester, 'Revisar');
    final shortX = tester.getRect(find.byKey(toggleKey)).left;
    await showRow(tester, 'Preparar la presentación');
    final longX = tester.getRect(find.byKey(toggleKey)).left;
    expect(longX, greaterThan(shortX));
  });

  testWidgets('Una tarea muy larga no desborda ni tapa el botón', (
    tester,
  ) async {
    const task =
        'Preparar la presentación del proyecto final y enviar el documento al equipo';
    await showRow(tester, task);
    final taskRect = tester.getRect(find.text(task));
    final buttonRect = tester.getRect(find.byKey(toggleKey));
    expect(taskRect.right, lessThan(buttonRect.left));
    final rowRect = tester.getRect(find.byType(FocusCurrentTaskRow));
    expect(buttonRect.right, lessThanOrEqualTo(rowRect.right + 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ver más y Ver menos siguen respondiendo', (tester) async {
    var expanded = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 308,
              height: 38,
              child: StatefulBuilder(
                builder: (_, setInnerState) => FocusCurrentTaskRow(
                  title: 'Preparar la presentación',
                  expanded: expanded,
                  showToggle: true,
                  onToggle: () => setInnerState(() => expanded = !expanded),
                  toggleKey: toggleKey,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Ver más ⌄'), findsOneWidget);
    await tester.tap(find.byKey(toggleKey));
    await tester.pump();
    expect(find.text('Ver menos ⌃'), findsOneWidget);
  });
}
