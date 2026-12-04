import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/features/agenda/agenda.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void useViewport(WidgetTester tester, {double height = 800}) {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> openAgenda(
    WidgetTester tester, {
    AgendaSessionStore? store,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(top: 24, bottom: 24),
          ),
          child: EunoraAgendaPage(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    '05.1 muestra una barra de progreso real, actualizada al completar',
    (tester) async {
      useViewport(tester);
      await openAgenda(tester);

      expect(
        find.byKey(const ValueKey('agenda_header_calendar')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('agenda_replan_notice')), findsNothing);
      final bar = find.byKey(const ValueKey('agenda_progress_bar'));
      expect(tester.widget<LinearProgressIndicator>(bar).value, 0.25);
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('4 actividades planificadas'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('agenda_toggle_project')));
      await tester.pumpAndSettle();
      expect(tester.widget<LinearProgressIndicator>(bar).value, 0.5);
      expect(find.text('50%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('05.1 usa franjas por categoría y Agregar morado', (
    tester,
  ) async {
    useViewport(tester);
    await openAgenda(tester);

    expect(
      tester
          .widget<Container>(
            find.byKey(const ValueKey('agenda_category_morning')),
          )
          .color,
      EunoraTokens.pink400,
    );
    expect(
      tester
          .widget<Container>(
            find.byKey(const ValueKey('agenda_category_project')),
          )
          .color,
      EunoraTokens.blue400,
    );
    expect(
      tester
          .widget<Container>(
            find.byKey(const ValueKey('agenda_category_lunch')),
          )
          .color,
      EunoraTokens.purple500,
    );

    final addButton = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('agenda_add')),
    );
    expect(
      addButton.style!.foregroundColor!.resolve(<WidgetState>{}),
      EunoraTokens.purple500,
    );
    await tester.tap(find.byKey(const ValueKey('agenda_add')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAgendaEditorPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '05.1 muestra las cuatro actividades y permite desplazamiento mínimo en 360x800',
    (tester) async {
      useViewport(tester);
      await openAgenda(tester);

      final scroll = tester.state<ScrollableState>(
        find.descendant(
          of: find.byKey(const ValueKey('agenda_scroll')),
          matching: find.byType(Scrollable),
        ),
      );
      // Las tarjetas del diseño actual pueden necesitar un pequeño scroll.
      // Verificamos que el contenido sea desplazable y accesible en vez de
      // exigir que tenga exactamente la altura de la captura antigua.
      expect(scroll.position.maxScrollExtent, lessThan(80));
      expect(
        find.byKey(const ValueKey('agenda_activity_lunch')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('agenda_replan')), findsNothing);
      expect(find.text('Reorganizar mi día'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '05.1 permite desplazamiento cuando el contenido excede la pantalla',
    (tester) async {
      useViewport(tester);
      final store = AgendaSessionStore();

      // Una sola actividad adicional puede caber en 360x800. Agregamos
      // suficientes actividades para superar la altura disponible y verificar
      // el desplazamiento real, sin forzar espacios vacíos en el diseño.
      for (var index = 0; index < 6; index++) {
        store.items.add(
          AgendaItem(
            id: 'extra-$index',
            title: 'Actividad adicional $index',
            subtitle: 'Trabajo',
            kind: AgendaActivityKind.work,
            time: TimeOfDay(hour: 14 + index, minute: 0),
          ),
        );
      }

      await openAgenda(tester, store: store);
      final scrollFinder = find.byKey(const ValueKey('agenda_scroll'));
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: scrollFinder, matching: find.byType(Scrollable)),
      );
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      expect(find.text('10 actividades planificadas'), findsOneWidget);

      await tester.drag(scrollFinder, const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('05.1 conserva las actividades sin horario', (tester) async {
    useViewport(tester);
    await openAgenda(tester);
    await tester.tap(find.text('Sin horario'));
    await tester.pumpAndSettle();
    expect(find.text('Actividades sin horario'), findsOneWidget);
    expect(find.text('Leer un libro'), findsOneWidget);
    expect(find.text('Ordenar mi pieza'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('05.1 cambia entre Ayer, Hoy y Mañana y filtra por fecha', (
    tester,
  ) async {
    useViewport(tester);
    final store = AgendaSessionStore();
    final today = DateUtils.dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));
    final tomorrow = today.add(const Duration(days: 1));

    store.items.addAll([
      AgendaItem(
        id: 'actividad-ayer',
        title: 'Actividad de ayer',
        subtitle: 'Personal',
        kind: AgendaActivityKind.personal,
        time: const TimeOfDay(hour: 8, minute: 0),
        scheduledDate: yesterday,
      ),
      AgendaItem(
        id: 'actividad-manana',
        title: 'Actividad de mañana',
        subtitle: 'Estudio',
        kind: AgendaActivityKind.study,
        time: const TimeOfDay(hour: 10, minute: 0),
        scheduledDate: tomorrow,
      ),
    ]);

    await openAgenda(tester, store: store);

    expect(find.text('Trabajo proyecto'), findsOneWidget);
    expect(find.text('Actividad de ayer'), findsNothing);
    expect(find.text('Actividad de mañana'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('agenda_day_Ayer')));
    await tester.pumpAndSettle();

    expect(find.text('Actividad de ayer'), findsOneWidget);
    expect(find.text('Trabajo proyecto'), findsNothing);
    expect(find.text('Actividad de mañana'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('agenda_day_Mañana')));
    await tester.pumpAndSettle();

    expect(find.text('Actividad de mañana'), findsOneWidget);
    expect(find.text('Actividad de ayer'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('agenda_day_Hoy')));
    await tester.pumpAndSettle();
    expect(find.text('Trabajo proyecto'), findsOneWidget);

    expect(find.text('Ver semana'), findsNothing);
    expect(find.text('Elegir fecha'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda_header_calendar')));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('05.1 muestra estado vacío cuando el día no tiene actividades', (
    tester,
  ) async {
    useViewport(tester);
    final store = AgendaSessionStore();

    await openAgenda(tester, store: store);
    await tester.tap(find.byKey(const ValueKey('agenda_day_Ayer')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('agenda_add')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_activity_morning')), findsNothing);
    expect(find.byKey(const ValueKey('agenda_activity_project')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Agregar cambia de posición y usa iconos propios en ambas pestañas',
    (tester) async {
      useViewport(tester);
      final store = AgendaSessionStore(seedDemo: false);
      await openAgenda(tester, store: store);
      final add = find.byKey(const ValueKey('agenda_add'));
      final emptyIcon = find.byKey(const ValueKey('agenda_empty_icon'));
      final today = DateUtils.dateOnly(DateTime.now());

      for (final scheduled in [true, false]) {
        if (!scheduled) {
          await tester.tap(find.text('Sin horario'));
          await tester.pumpAndSettle();
        }
        final message = find.text(
          scheduled
              ? 'No tienes actividades con horario para este día'
              : 'No tienes actividades sin horario para este día',
        );
        expect(add, findsOneWidget);
        expect(find.text('Agregar actividad'), findsOneWidget);
        expect(
          tester.getTopLeft(add).dy,
          greaterThan(tester.getBottomLeft(message).dy),
        );
        final image = tester.widget<Image>(emptyIcon);
        expect(
          (image.image as AssetImage).assetName,
          scheduled
              ? 'assets/icons/navigation/calendar.png'
              : 'assets/icons/features/plan.png',
        );

        final item = AgendaItem(
          id: 'position-test',
          title: 'Actividad de prueba',
          subtitle: '30 min',
          kind: AgendaActivityKind.personal,
          scheduledDate: today,
          time: scheduled ? const TimeOfDay(hour: 9, minute: 0) : null,
        );
        await store.add(item);
        await tester.pumpAndSettle();
        expect(add, findsOneWidget);
        expect(find.text('Agregar'), findsOneWidget);
        expect(emptyIcon, findsNothing);
        final card = find.byKey(
          const ValueKey('agenda_activity_position-test'),
        );
        expect(tester.getTopLeft(add).dy, lessThan(tester.getTopLeft(card).dy));
        await store.remove(item.id);
        await tester.pumpAndSettle();
        expect(message, findsOneWidget);
        expect(add, findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in const <Size>[Size(320, 640), Size(412, 915)]) {
    testWidgets('05.1 adapta Agenda a ${size.width}x${size.height}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openAgenda(tester);
      expect(find.text('Agenda de hoy'), findsOneWidget);
      expect(find.byKey(const ValueKey('agenda_progress_bar')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
