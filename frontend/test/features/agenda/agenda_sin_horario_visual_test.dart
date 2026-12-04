import 'package:eunora/core/theme/eunora_tokens.dart';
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
    for (final id in ['book', 'room', 'walk']) {
      final tile = find.byKey(ValueKey('agenda_flexible_icon_$id'));
      final image = tester.widget<Image>(
        find.descendant(of: tile, matching: find.byType(Image)),
      );
      final isHabit = id != 'room';
      expect(
        image.color,
        isHabit ? EunoraTokens.teal700 : EunoraTokens.pink600,
      );
      expect(image.colorBlendMode, BlendMode.srcIn);
      final decoration =
          tester.widget<Container>(tile).decoration! as BoxDecoration;
      expect(
        decoration.color,
        isHabit ? EunoraTokens.teal100 : EunoraTokens.pink100,
      );
    }
    expect(find.byKey(const ValueKey('agenda_plan_book')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_complete_book')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('agenda_flexible_notice')),
      findsOneWidget,
    );
    expect(find.text('No todo necesita un horario'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('AGE03 cancelar conserva el mismo elemento sin horario', (
    tester,
  ) async {
    final store = AgendaSessionStore();
    await tester.pumpWidget(MaterialApp(home: EunoraAgendaPage(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sin horario'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_plan_book')));
    await tester.pumpAndSettle();
    expect(find.text('Editar actividad'), findsOneWidget);
    expect(find.byType(EunoraAgendaEditorPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda_back')));
    await tester.pumpAndSettle();
    expect(store.items.where((item) => item.id == 'book'), hasLength(1));
    expect(store.items.singleWhere((item) => item.id == 'book').time, isNull);
  });

  testWidgets('AGE03 planificar en el editor conserva identidad y duración', (
    tester,
  ) async {
    final store = AgendaSessionStore();
    final original = store.items.singleWhere((item) => item.id == 'book');
    await tester.pumpWidget(MaterialApp(home: EunoraAgendaPage(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sin horario'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_plan_book')));
    await tester.pumpAndSettle();
    expect(find.text('Editar actividad'), findsOneWidget);
    final time = find.byKey(const ValueKey('agenda_choose_time'));
    await tester.ensureVisible(time);
    await tester.tap(time);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(store.items.where((item) => item.id == original.id), hasLength(1));
    final saved = store.items.singleWhere((item) => item.id == original.id);
    expect(saved.time, const TimeOfDay(hour: 9, minute: 0));
    expect(saved.durationMinutes, original.durationMinutes);
    expect(saved.goalId, original.goalId);
    expect(saved.completed, original.completed);
    expect(find.text('Agenda de hoy'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
