import 'dart:async';

import 'package:eunora/features/home/home.dart';

import 'package:eunora/features/messages_interventions/domain/context_support.dart';

import 'package:flutter/material.dart';

import 'package:flutter/rendering.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/home_message_rotation_test.dart' show HomeMessagesHarness;

const _title = ValueKey('home_intention_title');

const _message = ValueKey('home_intention_message');

const _card = ValueKey('home_current_intention');

const _fallback = 'Puedes retomar a tu ritmo.';

const _longMessage =
    'Recuerda que puedes avanzar a tu ritmo, dedicar tiempo a tus objetivos '
    'y descansar cuando lo necesites. No tienes que terminar todo hoy; '
    'cada pequeño paso también cuenta.';

class _Support extends ContextSupportRepository {
  String? message = _longMessage;

  int loads = 0;
  Future<void>? waiting;

  @override
  Future<ContextSupportData> load({
    required String trigger,

    String? goalId,

    String? interventionId,
  }) async {
    expect(trigger, 'start');

    loads++;
    await waiting;

    return ContextSupportData(
      message: message,

      messageTrigger: message == null ? null : 'start',

      messageReason: 'general',

      reason: 'Sin registros suficientes.',

      source: 'none',

      sampleSize: 0,

      observedDays: 0,
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 800);

    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.resetPhysicalSize);

    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    'Home embeds the full message and grows without moving greeting',

    (tester) async {
      viewport(tester);

      final support = _Support();

      var opened = 0;

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.25)),

            child: child!,
          ),

          home: EunoraHomePage(
            repository: DemoHomeRepository(),

            contextSupport: support,

            onOpenIntention: () async {
              opened++;
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      final message = find.byKey(_message);

      final card = find.byKey(_card);

      final title = find.byKey(_title);

      final greeting = find.text('Hola, Alex');

      final heading = find.text('Menos prisa.\nMás intención.');

      expect(find.text(_longMessage), findsOneWidget);

      expect(find.text('Tu mensaje personal'), findsNothing);

      expect(tester.widget<Text>(message).maxLines, isNull);

      expect(
        tester.renderObject<RenderParagraph>(message).didExceedMaxLines,

        isFalse,
      );

      expect(
        tester.getRect(title).bottom,

        lessThan(tester.getRect(message).top),
      );

      expect(
        tester.getRect(message).bottom,

        lessThan(tester.getRect(card).bottom),
      );

      expect(
        tester.getRect(card).bottom - tester.getRect(message).bottom,

        lessThanOrEqualTo(17 * 320 / 360),
      );

      expect(
        tester.getRect(card).bottom,

        lessThan(tester.getRect(heading).top),
      );

      final greetingTop = tester.getTopLeft(greeting);

      final height = tester.getSize(card).height;

      await tester.tapAt(tester.getCenter(title));

      await tester.pumpAndSettle();

      expect(opened, 1);

      expect(support.loads, 2);

      expect(find.text(_longMessage), findsOneWidget);

      support.message = null;

      support.refresh();

      await tester.pumpAndSettle();

      expect(message, findsOneWidget);

      expect(find.text(_fallback), findsOneWidget);

      expect(find.text(_longMessage), findsNothing);

      final bottomGap =
          tester.getRect(card).bottom - tester.getRect(message).bottom;

      expect(bottomGap, greaterThan(0));

      expect(bottomGap, lessThanOrEqualTo(17 * 320 / 360));

      final updatedGreetingTop = tester.getTopLeft(greeting);

      expect(updatedGreetingTop.dx, closeTo(greetingTop.dx, 0.01));

      expect(updatedGreetingTop.dy, closeTo(greetingTop.dy, 0.01));

      expect(tester.getSize(card).height, lessThan(height));

      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());

      support.dispose();
    },
  );

  testWidgets(
    'Home rotates personal messages when reopened without consuming notification limits',

    (tester) async {
      viewport(tester);

      final harness = HomeMessagesHarness();

      await harness.api.sessions.connect();

      final repository = DemoHomeRepository();

      Widget home() => MaterialApp(
        home: EunoraHomePage(
          repository: repository,

          contextSupport: harness.support,
        ),
      );

      await tester.pumpWidget(home());

      await tester.pumpAndSettle();

      expect(find.text('Mi mensaje a'), findsOneWidget);

      expect(find.byKey(_message), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());

      await tester.pumpAndSettle();

      await tester.pumpWidget(home());

      await tester.pumpAndSettle();

      expect(find.byKey(_message), findsOneWidget);

      expect(find.text('Mi mensaje b'), findsOneWidget);

      expect(find.text('Mi mensaje a'), findsNothing);

      expect(find.byKey(_title), findsOneWidget);

      expect(find.text('Tu mensaje personal'), findsNothing);

      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());

      harness.support.dispose();
    },
  );

  testWidgets(
    'pull refresh waits for the new message and works with short content',
    (tester) async {
      viewport(tester);
      final support = _Support();
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraHomePage(
            repository: DemoHomeRepository(),
            contextSupport: support,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initial = support.loads;
      final gate = Completer<void>();
      support.waiting = gate.future;
      support.message = 'Actualizado';
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, 450),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(support.loads, initial + 1);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Actualizado'), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsNothing);
    },
  );
}
