import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _longText =
    'Preparar la entrega final y revisar los anexos del informe con el '
    'equipo completo, incluyendo recomendaciones y observaciones extensas';

class _LongContentRepository implements FocusPreparationRepository {
  @override
  Future<FocusPreparation> load({AgendaActivity? activity}) async =>
      FocusPreparation(
        activity: activity,
        suggestedFocusMinutes: 30,
        suggestedBreakMinutes: 10,
        suggestionExplanation: List.filled(3, _longText).join(' '),
        personalMessage: _longText,
        preferQuietNotifications: true,
        steps: [
          for (var index = 0; index < 12; index++)
            FocusStep(id: 'step-$index', title: '$index. $_longText'),
        ],
      );

  @override
  Future<void> saveMessage({
    AgendaActivity? activity,
    required String message,
  }) async {}
}

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget appWithLargeText(Widget child, {double scale = 1.6}) => MaterialApp(
    builder: (context, routeChild) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: routeChild!,
    ),
    home: child,
  );

  testWidgets('02.2: recomendación y lista larga no pisan mensaje ni CTA', (
    tester,
  ) async {
    viewport(tester, const Size(320, 640));
    await tester.pumpWidget(
      appWithLargeText(
        EunoraPrepareFocusPage(
          repository: _LongContentRepository(),
          selectedActivity: null,
          eligibleActivities: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final notification = find.byKey(
      const ValueKey('prepare_notifications_toggle'),
    );
    final tasks = find.byKey(const ValueKey('prepare_tasks_section'));
    final message = find.byKey(const ValueKey('prepare_message_section'));
    final start = find.byKey(const ValueKey('prepare_start_focus'));

    expect(notification, findsOneWidget);
    expect(tasks, findsOneWidget);
    expect(message, findsOneWidget);
    expect(start, findsOneWidget);
    expect(
      tester.getBottomLeft(notification).dy,
      lessThan(tester.getTopLeft(tasks).dy),
    );
    expect(
      tester.getBottomLeft(tasks).dy,
      lessThan(tester.getTopLeft(message).dy),
    );
    expect(
      tester.getBottomLeft(message).dy,
      lessThan(tester.getTopLeft(start).dy),
    );
    expect(tester.takeException(), isNull);

    // La altura de 02.2 la decide el contenido; la pantalla se desplaza.
    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const ValueKey('focus_intrinsic_scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    await tester.ensureVisible(start);
    await tester.pump();
    expect(
      tester.getRect(start).overlaps(const Rect.fromLTWH(0, 0, 320, 640)),
      isTrue,
    );
  });

  testWidgets('02.2: Personalizado empuja todas las secciones 28 unidades', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraPrepareFocusPage(
          repository: _LongContentRepository(),
          selectedActivity: null,
          eligibleActivities: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final notification = find.byKey(
      const ValueKey('prepare_notifications_toggle'),
    );
    final before = tester.getTopLeft(notification).dy;
    await tester.tap(find.bySemanticsLabel('Personalizar duración'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '42');
    await tester.enterText(find.byType(TextFormField).last, '8');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Personalizado'), findsOneWidget);
    expect(tester.getTopLeft(notification).dy - before, closeTo(28, .5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sección de objetivo crece y mantiene Ver más accesible', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    var tapped = false;
    await tester.pumpWidget(
      appWithLargeText(
        Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 308,
              child: FocusActivityTaskSection(
                activityTitle: _longText,
                currentTaskRow: FocusCurrentTaskRow(
                  title: _longText,
                  expanded: false,
                  showToggle: true,
                  onToggle: () => tapped = true,
                  toggleKey: const ValueKey('responsive_toggle'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final title = find.text(_longText);
    // El título aparece también en el row; seleccionamos el primero.
    final titleRect = tester.getRect(title.first);
    final taskLabelRect = tester.getRect(find.text('Tarea en progreso'));
    expect(titleRect.bottom, lessThanOrEqualTo(taskLabelRect.top));
    await tester.tap(find.byKey(const ValueKey('responsive_toggle')));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('02.3 y 02.4: acciones alcanzables con objetivo largo', (
    tester,
  ) async {
    viewport(tester, const Size(320, 640));
    final activity = AgendaActivity(
      id: 'large-objective',
      startsAt: DateTime(2026, 10, 29, 12),
      title: _longText,
      category: AgendaCategory.study,
      completed: false,
    );
    final plan = FocusSessionPlan(
      preparation: FocusPreparation(
        activity: activity,
        steps: const [FocusStep(id: '1', title: _longText)],
        suggestedFocusMinutes: 25,
        suggestedBreakMinutes: 5,
      ),
      focusMinutes: 25,
      breakMinutes: 5,
      quietNotificationsRequested: false,
    );
    await tester.pumpWidget(appWithLargeText(EunoraFocusTimerPage(plan: plan)));
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('focus_tasks_toggle')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('focus_tasks_toggle')));
    await tester.pump();
    final finishText = find.text('Finalizar sesión');
    await tester.ensureVisible(finishText);
    await tester.pump();
    expect(
      tester.getBottomLeft(find.byType(FocusActivityTaskSection)).dy,
      lessThan(tester.getTopLeft(find.text('Avisos sin silenciar ›')).dy),
    );
    expect(
      tester.getBottomLeft(find.text('Avisos sin silenciar ›')).dy,
      lessThan(tester.getTopLeft(finishText).dy),
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(appWithLargeText(EunoraFocusBreakPage(plan: plan)));
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('break_tasks_toggle')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('break_tasks_toggle')));
    await tester.pump();
    final finishBreak = find.byKey(const ValueKey('break_finish'));
    await tester.ensureVisible(finishBreak);
    await tester.pump();
    expect(
      tester.getBottomLeft(find.byType(FocusActivityTaskSection)).dy,
      lessThan(tester.getTopLeft(find.text('Avisos sin silenciar ›')).dy),
    );
    expect(
      tester.getBottomLeft(find.text('Avisos sin silenciar ›')).dy,
      lessThan(tester.getTopLeft(finishBreak).dy),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
