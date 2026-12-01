import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/app/eunora_app.dart';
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
    'remote rest without local configuration can finish or continue without a zero-duration clock',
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
      await tester.ensureVisible(find.text('Reanudar sesión'));
      await tester.tap(find.text('Reanudar sesión'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(restarted.sessions.phase, 'work');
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
    'process restart without network exposes local focus through the app session gate',
    (tester) async {
      await viewport(tester);
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      server.time = server.time.add(const Duration(minutes: 10));
      await h.sessions.event('pause');
      server.offline = true;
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
      expect(find.text('No pudimos recuperar tu sesión'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
      await pump(tester);
      await tester.tap(find.text('Recuperar sesión de foco'));
      await pump(tester);
      expect(find.text('20:00'), findsOneWidget);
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
