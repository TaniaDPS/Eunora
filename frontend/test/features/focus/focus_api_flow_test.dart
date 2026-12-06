import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/app/eunora_app.dart';
import 'package:eunora/core/reminders/focus_system_notice.dart';
import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_focus_sessions_test.dart'
    show FocusServer, FocusHarness, focusPlan;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'review P1 discard requires absence, explicit confirmation and a fresh successful check',
    (tester) async {
      final server = FocusServer()..rejectStart = 422;
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EunoraFocusTimerPage(
                      plan: h.sessions.plan,
                      progress: h.sessions.progress(),
                      sessions: h.sessions,
                    ),
                  ),
                ),
                child: const Text('Abrir foco'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir foco'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Descartar inicio rechazado'), findsNothing);
      await tester.ensureVisible(find.text('Comprobar inicio en el servidor'));
      await tester.tap(find.text('Comprobar inicio en el servidor'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.ensureVisible(find.text('Descartar inicio rechazado'));
      await tester.tap(find.text('Descartar inicio rechazado'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('Cancelar'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(h.sessions.pending, isTrue);
      await tester.tap(find.text('Descartar inicio rechazado'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      server.offline = true;
      await tester.tap(find.widgetWithText(FilledButton, 'Descartar inicio'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(h.sessions.pending, isTrue);
      expect(find.byType(EunoraFocusTimerPage), findsOneWidget);
      expect(find.text('Descartar inicio rechazado'), findsNothing);
      server.offline = false;
      await tester.ensureVisible(find.text('Comprobar inicio en el servidor'));
      await tester.tap(find.text('Comprobar inicio en el servidor'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.ensureVisible(find.text('Descartar inicio rechazado'));
      await tester.tap(find.text('Descartar inicio rechazado'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.widgetWithText(FilledButton, 'Descartar inicio'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(h.sessions.exists, isFalse);
      expect(find.text('Abrir foco'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'remote rest without local configuration closes without a zero-duration clock',
    (tester) async {
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan(focus: 10, rest: 5));
      server.time = server.time.add(const Duration(minutes: 10));
      await h.sessions.settleDeadline();
      SharedPreferences.setMockInitialValues({});
      final restarted = FocusHarness(server, credentials: h.credentials);
      await restarted.sessions.restore();
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraFocusTimerPage(
            plan: restarted.sessions.plan,
            progress: restarted.sessions.progress(),
            sessions: restarted.sessions,
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(EunoraFocusBreakPage), findsNothing);
      expect(restarted.sessions.ended, isTrue);
      expect(find.text('Sesión finalizada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  Future<void> viewport(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> pump(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets(
    'API timer pauses, resumes and confirms finish on the existing result screen',
    (tester) async {
      await viewport(tester);
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan(withTask: true));
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraFocusTimerPage(
            plan: h.sessions.plan,
            progress: h.sessions.progress(),
            sessions: h.sessions,
          ),
        ),
      );
      await pump(tester);
      expect(find.text('30:00'), findsOneWidget);
      expect(
        find.byKey(const Key('focus-test-notice')),
        const bool.fromEnvironment('EUNORA_FOCUS_TEST_NOTICE')
            ? findsOneWidget
            : findsNothing,
      );
      server.time = server.time.add(const Duration(minutes: 10));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('20:00'), findsOneWidget);
      await tester.ensureVisible(find.text('Pausar sesión'));
      await tester.tap(find.text('Pausar sesión'));
      await pump(tester);
      expect(server.session!['phase'], 'paused_work');
      server.time = server.time.add(const Duration(minutes: 5));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('20:00'), findsOneWidget);
      await tester.tap(find.text('Reanudar sesión'));
      await pump(tester);
      expect(server.session!['phase'], 'work');
      await tester.tap(find.text('Finalizar sesión'));
      await pump(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Finalizar'));
      await pump(tester);
      expect(find.byType(EunoraFocusResultPage), findsOneWidget);
      expect(server.session!['outcome'], 'completed');
      expect(server.current['effective_duration_seconds'], 600);
      expect(server.taskCompleted, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'back arrow abandons focus and identical preparation starts a new timer',
    (tester) async {
      await viewport(tester);
      final server = FocusServer();
      final h = FocusHarness(server);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraPrepareFocusPage(
            repository: EmptyFocusPreparationRepository(),
            sessions: h.sessions,
            selectedActivity: null,
            eligibleActivities: const [],
          ),
        ),
      );
      await pump(tester);
      final start = find.byKey(const ValueKey('prepare_start_focus'));
      await tester.ensureVisible(start);
      await pump(tester);
      await tester.tap(start);
      await pump(tester);
      expect(find.text('30:00'), findsOneWidget);
      final oldId = h.sessions.activeServerId;
      server.time = server.time.add(const Duration(minutes: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('28:00'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Volver a Preparar enfoque'));
      await pump(tester);
      expect(find.text('¿Salir de la sesión?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Salir'));
      await pump(tester);
      expect(find.byType(EunoraPrepareFocusPage), findsOneWidget);
      expect(find.byType(EunoraFocusResultPage), findsNothing);
      expect(server.session!['outcome'], 'abandoned');
      expect(h.sessions.hasPendingOrActiveJournal, isFalse);
      await tester.ensureVisible(start);
      await pump(tester);
      await tester.tap(start);
      await pump(tester);
      expect(find.byType(EunoraFocusTimerPage), findsOneWidget);
      expect(find.byType(EunoraFocusResultPage), findsNothing);
      expect(find.text('30:00'), findsOneWidget);
      expect(h.sessions.activeServerId, isNot(oldId));
      expect(h.sessions.phase, 'work');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'starting identical focus after an unacknowledged result opens a fresh timer',
    (tester) async {
      await viewport(tester);
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      final oldId = h.sessions.nativeSessionId;
      server.time = server.time.add(const Duration(seconds: 23));
      await h.sessions.finish();
      expect(h.sessions.hasPendingOrActiveJournal, isFalse);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraPrepareFocusPage(
            repository: EmptyFocusPreparationRepository(),
            sessions: h.sessions,
            selectedActivity: null,
            eligibleActivities: const [],
          ),
        ),
      );
      await pump(tester);
      final start = find.byKey(const ValueKey('prepare_start_focus'));
      await tester.ensureVisible(start);
      await pump(tester);
      await tester.tap(start);
      await pump(tester);
      expect(find.byType(EunoraFocusTimerPage), findsOneWidget);
      expect(find.byType(EunoraFocusResultPage), findsNothing);
      expect(find.text('30:00'), findsOneWidget);
      expect(h.sessions.nativeSessionId, isNot(oldId));
      expect(h.sessions.phase, 'work');
      expect(h.sessions.completedBlocks, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'start focus closes an old paused cycle instead of reopening it',
    (tester) async {
      await viewport(tester);
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      final oldId = h.sessions.nativeSessionId;
      server.time = server.time.add(const Duration(seconds: 23));
      await h.sessions.event('pause');
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraPrepareFocusPage(
            repository: EmptyFocusPreparationRepository(),
            sessions: h.sessions,
            selectedActivity: null,
            eligibleActivities: const [],
          ),
        ),
      );
      await pump(tester);
      final start = find.byKey(const ValueKey('prepare_start_focus'));
      await tester.ensureVisible(start);
      await tester.tap(start);
      await pump(tester);
      expect(find.byType(EunoraFocusTimerPage), findsOneWidget);
      expect(find.byType(EunoraFocusResultPage), findsNothing);
      expect(find.text('30:00'), findsOneWidget);
      expect(h.sessions.nativeSessionId, isNot(oldId));
      expect(h.sessions.completedBlocks, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'restoration opens the existing break screen with remaining persisted time',
    (tester) async {
      await viewport(tester);
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan(focus: 10, rest: 5));
      server.time = server.time.add(const Duration(minutes: 12));
      final restarted = FocusHarness(server, credentials: h.credentials);
      await restarted.sessions.restore();
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraFocusTimerPage(
            plan: restarted.sessions.plan,
            progress: restarted.sessions.progress(),
            sessions: restarted.sessions,
          ),
        ),
      );
      await pump(tester);
      expect(find.byType(EunoraFocusBreakPage), findsOneWidget);
      expect(find.text('03:00'), findsOneWidget);
      expect(restarted.sessions.workElapsed.inMinutes, 10);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'offline finish is visibly pending; retry confirms it exactly once',
    (tester) async {
      await viewport(tester);
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraFocusTimerPage(
            plan: h.sessions.plan,
            progress: h.sessions.progress(),
            sessions: h.sessions,
          ),
        ),
      );
      await pump(tester);
      server.offline = true;
      await tester.ensureVisible(find.text('Finalizar sesión'));
      await tester.tap(find.text('Finalizar sesión'));
      await pump(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Finalizar'));
      await pump(tester);
      expect(find.byType(EunoraFocusResultPage), findsOneWidget);
      expect(find.textContaining('Pendiente de sincronizar'), findsOneWidget);
      expect(server.session!['outcome'], 'active');
      server.offline = false;
      await tester.tap(find.text('Reintentar sincronización'));
      await pump(tester);
      expect(h.sessions.pending, isFalse);
      expect(
        server.events.where((e) => e['action'] == 'completed'),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'process restart without network preserves the journal without offering session recovery',
    (tester) async {
      await viewport(tester);
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      server.time = server.time.add(const Duration(minutes: 10));
      await h.sessions.event('pause');
      server.offline = true;
      final restarted = FocusHarness(server, credentials: h.credentials);
      // Widget tests have no Android service. Explicitly model an unavailable
      // native clock instead of waiting on an unhandled platform message.
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        FocusSystemNotice.channel,
        (_) async => {'supported': false},
      );
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(FocusSystemNotice.channel, null),
      );
      await tester.pumpWidget(
        EunoraApp(
          dependencies: AppDependencies(
            api: restarted.api,
            focusSessions: restarted.sessions,
            homeRepository: DemoHomeRepository(),
          ),
        ),
      );
      // Restoration now also checks profile deletion, notification return and
      // the onboarding draft. Wait for the real navigation, not eight frames.
      final focusTab = find.byKey(const ValueKey('nav_tab_1'));
      for (var i = 0; i < 100 && focusTab.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('No pudimos recuperar tu sesión'), findsNothing);
      expect(focusTab, findsOneWidget);
      await tester.tap(focusTab);
      await pump(tester);
      expect(find.text('Recuperar sesión de foco'), findsNothing);
      expect(find.byType(EunoraFocusTimerPage), findsNothing);
      expect(find.byType(EunoraFocusResultPage), findsNothing);
      expect(restarted.sessions.workElapsed.inMinutes, 10);
      expect(restarted.sessions.phase, 'paused_work');
      expect(
        server.requests.where(
          (r) => r.url.path.endsWith('/sessions/anonymous'),
        ),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '401 keeps the session recovery gate and does not open saved focus',
    (tester) async {
      await viewport(tester);
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      server.authStatus = 401;
      final restarted = FocusHarness(server, credentials: h.credentials);
      await tester.pumpWidget(
        EunoraApp(
          dependencies: AppDependencies(
            api: restarted.api,
            focusSessions: restarted.sessions,
            homeRepository: DemoHomeRepository(),
          ),
        ),
      );
      await pump(tester);
      expect(find.text('No pudimos recuperar tu sesión'), findsOneWidget);
      expect(find.byType(EunoraFocusTimerPage), findsNothing);
      expect(find.byKey(const ValueKey('nav_tab_1')), findsNothing);
      expect(
        server.requests.where(
          (r) => r.url.path.endsWith('/sessions/anonymous'),
        ),
        hasLength(1),
      );
    },
  );
}
