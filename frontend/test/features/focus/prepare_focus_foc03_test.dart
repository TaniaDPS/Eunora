import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/goals/widgets/goal_support_message_picker.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'prepare_focus_lifecycle_test.dart'
    show PendingPreparationRepository, pause, resume;

void main() {
  testWidgets(
    'FOC03 reuses MSG01 and retains draft through refresh and reopening',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      resume(tester);
      final repository = PendingPreparationRepository();
      final messages = EmptyMessagesInterventionsRepository();
      await messages.saveMessage(
        const EunoraMessage(
          id: 'one',
          text: 'Cada paso cuenta',
          active: true,
          triggers: {EunoraMessageTrigger.home},
        ),
      );
      final draft = FocusPreparationDraft();
      final activity = AgendaActivity(
        id: 'agenda-one',
        title: 'Leer',
        startsAt: DateTime(2026, 12, 4, 9),
        category: AgendaCategory.study,
        completed: false,
      );
      Widget page() => MaterialApp(
        home: EunoraPrepareFocusPage(
          repository: repository,
          messagesRepository: messages,
          selectedActivity: activity,
          eligibleActivities: [activity],
          draft: draft,
        ),
      );
      await tester.pumpWidget(page());
      repository.complete(0, 'Contexto inicial');
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Personalizar duración'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '42');
      await tester.enterText(find.byType(TextFormField).last, '8');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('prepare_message_field'));
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byType(GoalSupportMessagePicker), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('goal_support_one')));
      await tester.pumpAndSettle();
      expect(find.text('“Cada paso cuenta”'), findsOneWidget);
      expect(repository.saved, ['Cada paso cuenta']);
      pause(tester);
      resume(tester);
      await tester.pump();
      // El formulario no se desmonta mientras se actualiza la sugerencia.
      expect(find.text('“Cada paso cuenta”'), findsOneWidget);
      expect(find.text('42 min +\n8 min de descanso'), findsOneWidget);
      repository.complete(1, 'Contexto nuevo');
      await tester.pumpAndSettle();
      expect(find.text('Contexto inicial'), findsNothing);
      expect(find.text('Contexto nuevo'), findsOneWidget);
      expect(find.text('“Cada paso cuenta”'), findsOneWidget);
      expect(find.text('42 min +\n8 min de descanso'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('prepare_notifications_toggle')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page());
      repository.complete(2, 'Contexto al regresar');
      await tester.pumpAndSettle();
      expect(find.text('“Cada paso cuenta”'), findsOneWidget);
      expect(find.text('42 min +\n8 min de descanso'), findsNothing);
      expect(
        tester
            .widget<Semantics>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics &&
                    widget.properties.label == 'Duración Equilibrado',
              ),
            )
            .properties
            .selected,
        isTrue,
      );
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('goal_support_one')),
          matching: find.byIcon(Icons.check_circle),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('“Cada paso cuenta”'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
