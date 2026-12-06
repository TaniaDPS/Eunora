import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_product_p06_test.dart'
    show ProductHarness, ProductServer;

class _Messages extends EmptyMessagesInterventionsRepository {
  bool reject = false;

  @override
  Future<List<EunoraMessage>> loadMessages() async {
    if (reject) throw StateError('No disponible');
    return super.loadMessages();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'MSG01: select, save, reopen, cancel and remove support message',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final h = ProductHarness(ProductServer());
      final messages = _Messages();
      await messages.saveMessage(
        const EunoraMessage(
          id: 'one',
          text: 'Cada paso cuenta',
          active: true,
          triggers: {EunoraMessageTrigger.home},
        ),
      );
      await messages.saveMessage(
        const EunoraMessage(
          id: 'two',
          text: 'Avanza a tu ritmo',
          active: false,
          triggers: {EunoraMessageTrigger.home},
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsGoalsPage(
            repository: h.goals,
            messagesRepository: messages,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tapKey(String key) async {
        final finder = find.byKey(ValueKey(key));
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tapKey('goals_create');
      await tester.enterText(
        find.byKey(const ValueKey('goal_title_field')),
        'Leer',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tapKey('goal_message_field');
      expect(
        find.byKey(const ValueKey('eunora_selection_page')),
        findsOneWidget,
      );
      expect(find.text('Mensajes activos'), findsOneWidget);
      expect(find.text('Mensajes inactivos'), findsOneWidget);
      await tapKey('goal_support_one');
      expect(find.text('Cada paso cuenta'), findsOneWidget);
      await tapKey('goal_save');
      final goal = (await h.goals.loadGoals()).single;
      expect(goal.supportMessageId, 'one');
      expect(goal.supportMessage, 'Cada paso cuenta');
      await tapKey('goal_edit_${goal.id}');
      expect(find.text('Cada paso cuenta'), findsOneWidget);
      await tapKey('goal_message_field');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('goal_support_one')),
          matching: find.byIcon(Icons.check_circle),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('Cada paso cuenta'), findsOneWidget);
      await tapKey('goal_message_field');
      await tapKey('goal_support_none');
      await tapKey('goal_save');
      final cleared = (await h.goals.loadGoals()).single;
      expect(cleared.supportMessageId, isNull);
      expect(cleared.supportMessage, isNull);
      expect(await messages.loadMessages(), hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MSG01: compact editor and short message list need no scrolling',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final h = ProductHarness(ProductServer());
      final messages = _Messages();
      await messages.saveMessage(
        const EunoraMessage(
          id: 'short',
          text: 'Cada paso cuenta',
          active: true,
          triggers: {EunoraMessageTrigger.home},
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraGoalEditorPage(
            repository: h.goals,
            messagesRepository: messages,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final editor = find.byKey(const ValueKey('goal_editor_scroll'));
      final scrollable = find.descendant(
        of: editor,
        matching: find.byType(Scrollable),
      );
      expect(
        tester
            .state<ScrollableState>(scrollable.first)
            .position
            .maxScrollExtent,
        closeTo(0, 1),
      );
      final taskLabel = tester.widget<Text>(
        find.text('Tareas para lograrlo · Opcional'),
      );
      final messageLabel = tester.widget<Text>(
        find.text('Mensaje de apoyo · Opcional'),
      );
      expect(messageLabel.style, taskLabel.style);
      final selector = find.byKey(const ValueKey('goal_message_field'));
      await tester.tap(selector);
      await tester.pumpAndSettle();
      final list = find.byKey(const ValueKey('goal_support_message_list'));
      final listScrollable = find.descendant(
        of: list,
        matching: find.byType(Scrollable),
      );
      expect(
        tester.state<ScrollableState>(listScrollable).position.maxScrollExtent,
        closeTo(0, 1),
      );
      expect(
        tester
            .getSize(find.byKey(const ValueKey('eunora_selection_page')))
            .height,
        closeTo(800 * .86, 2),
      );
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      final footer = find.byKey(const ValueKey('goal_save'));
      final footerBottom = tester.getBottomLeft(footer).dy;
      for (var i = 0; i < 8; i++) {
        final add = find.byKey(const ValueKey('goal_add_step'));
        await tester.ensureVisible(add);
        await tester.tap(add);
        await tester.pumpAndSettle();
      }
      expect(
        tester
            .state<ScrollableState>(scrollable.first)
            .position
            .maxScrollExtent,
        greaterThan(0),
      );
      expect(tester.getBottomLeft(footer).dy, closeTo(footerBottom, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('MSG01: error, retry and empty messages', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = ProductHarness(ProductServer());
    final messages = _Messages()..reject = true;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraGoalEditorPage(
          repository: h.goals,
          messagesRepository: messages,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final selector = find.byKey(const ValueKey('goal_message_field'));
    await tester.ensureVisible(selector);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(find.text('No pudimos cargar tus mensajes.'), findsOneWidget);
    messages.reject = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Aún no tienes mensajes personales.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
