import 'package:eunora/features/agenda/agenda.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('05.2 muestra iconos, dos acciones y aviso informativo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: EunoraAgendaPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sin horario'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('agenda_flexible_icon_book')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('agenda_flexible_icon_room')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('agenda_flexible_icon_walk')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('agenda_plan_book')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_complete_book')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('agenda_flexible_notice')),
      findsOneWidget,
    );
    expect(find.text('No todo necesita un horario'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
