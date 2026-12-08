import 'dart:async';

import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_focus_sessions_test.dart'
    show FocusHarness, FocusServer, focusPlan, taskId;

class _DelayedTaskServer extends FocusServer {
  final taskGate = Completer<void>();
  bool taskUpdateStarted = false;

  @override
  Future<http.Response> send(http.Request request) async {
    if (request.method == 'PATCH' &&
        request.url.path.endsWith('/tasks/$taskId')) {
      taskUpdateStarted = true;
      await taskGate.future;
    }
    return super.send(request);
  }
}

const _longTitle =
    'Preparar el informe final, revisar los anexos y entregar al equipo '
    'las correcciones pendientes del proyecto';

FocusSessionPlan _plan({int taskCount = 12}) => FocusSessionPlan(
  preparation: FocusPreparation(
    activity: AgendaActivity(
      id: 'foc04',
      startsAt: DateTime(2026, 12, 5, 10),
      title: _longTitle,
      category: AgendaCategory.study,
      completed: false,
    ),
    steps: [
      for (var i = 0; i < taskCount; i++)
        FocusStep(id: 't$i', title: 'Tarea $i: $_longTitle'),
    ],
    suggestedFocusMinutes: 25,
    suggestedBreakMinutes: 5,
  ),
  focusMinutes: 25,
  breakMinutes: 5,
  message: 'Recordar que puedo avanzar a mi propio ritmo.',
  quietNotificationsRequested: false,
);

void _viewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _app(Widget child, {double scale = 1}) => MaterialApp(
  builder: (context, route) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(scale),
      padding: const EdgeInsets.only(top: 24, bottom: 24),
      viewPadding: const EdgeInsets.only(top: 24, bottom: 24),
    ),
    child: route!,
  ),
  home: child,
);

Finder _key(String value) => find.byKey(ValueKey(value));

ScrollableState _scroll(WidgetTester tester) => tester.state<ScrollableState>(
  find
      .descendant(
        of: _key('focus_session_scroll'),
        matching: find.byType(Scrollable),
      )
      .first,
);

void _visible(WidgetTester tester, Finder finder, Size size) {
  expect(finder.hitTestable(), findsOneWidget);
  final rect = tester.getRect(finder);
  expect(rect.top, greaterThanOrEqualTo(24));
  expect(rect.bottom, lessThanOrEqualTo(size.height - 24));
}

void main() {
  for (final size in const [Size(320, 640), Size(360, 800), Size(412, 915)]) {
    for (final rest in [false, true]) {
      final label = rest ? 'descanso' : 'enfoque';
      testWidgets(
        'FOC04 $label ${size.width}x${size.height} acciones visibles',
        (tester) async {
          _viewport(tester, size);
          final plan = _plan();
          await tester.pumpWidget(
            _app(
              rest
                  ? EunoraFocusBreakPage(plan: plan)
                  : EunoraFocusTimerPage(plan: plan),
            ),
          );
          await tester.pump();
          final pause = _key(
            rest ? 'break_pause_toggle' : 'focus_pause_toggle',
          );
          final finish = _key(rest ? 'break_finish' : 'focus_finish');
          final toggle = _key(
            rest ? 'break_tasks_toggle' : 'focus_tasks_toggle',
          );
          expect(_scroll(tester).position.pixels, closeTo(0, .1));
          for (final control in [
            _key('focus_session_clock'),
            pause,
            finish,
            if (rest) _key('break_skip'),
          ]) {
            _visible(tester, control, size);
          }
          expect(
            find.textContaining(RegExp(r'no molestar', caseSensitive: false)),
            findsNothing,
          );
          final pauseRect = tester.getRect(pause);
          final finishRect = tester.getRect(finish);
          expect(pauseRect.top, closeTo(finishRect.top, .1));
          expect(pauseRect.bottom, closeTo(finishRect.bottom, .1));
          await tester.tap(pause);
          await tester.pump();
          expect(
            find.text(rest ? 'Reanudar descanso' : 'Reanudar sesión'),
            findsOneWidget,
          );
          expect(_scroll(tester).position.pixels, closeTo(0, .1));
          await tester.tap(pause);
          await tester.pump();
          expect(
            find.text(rest ? 'Pausar descanso' : 'Pausar sesión'),
            findsOneWidget,
          );
          await tester.ensureVisible(toggle);
          await tester.pump();
          _visible(tester, toggle, size);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  for (final rest in [false, true]) {
    final label = rest ? 'descanso' : 'enfoque';
    testWidgets('FOC04 $label: tareas largas no desplazan los controles', (
      tester,
    ) async {
      const size = Size(360, 800);
      _viewport(tester, size);
      final plan = _plan();
      final progress = FocusSessionProgress(plan);
      await tester.pumpWidget(
        _app(
          rest
              ? EunoraFocusBreakPage(plan: plan, progress: progress)
              : EunoraFocusTimerPage(plan: plan, progress: progress),
        ),
      );
      await tester.pump();
      final toggle = _key(rest ? 'break_tasks_toggle' : 'focus_tasks_toggle');
      final finish = _key(rest ? 'break_finish' : 'focus_finish');
      final pause = _key(rest ? 'break_pause_toggle' : 'focus_pause_toggle');
      final finishBefore = tester.getRect(finish);
      await tester.tap(toggle);
      await tester.pump();
      expect(_scroll(tester).position.maxScrollExtent, greaterThan(0));
      final last = _key('focus_task_row_t11');
      await tester.ensureVisible(last);
      await tester.pump();
      expect(_scroll(tester).position.pixels, greaterThan(0));
      await tester.tap(last);
      await tester.pump();
      expect(progress.isStepCompleted('t11'), isTrue);
      expect(tester.getRect(finish), finishBefore);
      _visible(tester, finish, size);
      _visible(tester, pause, size);
      if (rest) _visible(tester, _key('break_skip'), size);
      await tester.ensureVisible(toggle);
      await tester.pump();
      await tester.tap(toggle);
      await tester.pump();
      expect(_scroll(tester).position.maxScrollExtent, closeTo(0, .1));
      expect(_scroll(tester).position.pixels, closeTo(0, .1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final rest in [false, true]) {
    final label = rest ? 'descanso' : 'enfoque';
    testWidgets('FOC04 $label: pantalla pequeña y letra ampliada', (
      tester,
    ) async {
      const size = Size(320, 480);
      _viewport(tester, size);
      final plan = _plan(taskCount: 2);
      await tester.pumpWidget(
        _app(
          rest
              ? EunoraFocusBreakPage(plan: plan)
              : EunoraFocusTimerPage(plan: plan),
          scale: 2,
        ),
      );
      await tester.pump();
      expect(_scroll(tester).position.maxScrollExtent, greaterThan(0));
      final clock = _key('focus_session_clock');
      await tester.ensureVisible(clock);
      await tester.pump();
      _visible(tester, clock, size);
      expect(tester.widget<Text>(clock).style?.fontSize, 32);
      expect(MediaQuery.textScalerOf(tester.element(clock)).scale(32), 64);
      final finish = _key(rest ? 'break_finish' : 'focus_finish');
      await tester.ensureVisible(finish);
      await tester.pump();
      _visible(tester, finish, size);
      await tester.tap(finish);
      await tester.pump();
      expect(
        find.text(rest ? '¿Terminar por hoy?' : '¿Finalizar sesión?'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final rest in [false, true]) {
    final label = rest ? 'descanso' : 'enfoque';
    testWidgets(
      'FOC04 $label: tarea accesible bajo el reloj y acciones fijas',
      (tester) async {
        const size = Size(412, 915);
        _viewport(tester, size);
        final plan = _plan(taskCount: 1);
        final progress = FocusSessionProgress(plan);
        await tester.pumpWidget(
          _app(
            rest
                ? EunoraFocusBreakPage(plan: plan, progress: progress)
                : EunoraFocusTimerPage(plan: plan, progress: progress),
          ),
        );
        await tester.pump();
        final ring = _key('focus_session_ring');
        final toggle = _key(rest ? 'break_tasks_toggle' : 'focus_tasks_toggle');
        final pause = _key(rest ? 'break_pause_toggle' : 'focus_pause_toggle');
        final finish = _key(rest ? 'break_finish' : 'focus_finish');
        final ringSize = tester.getSize(ring);
        final finishBefore = tester.getRect(finish);
        expect(ringSize.width, greaterThanOrEqualTo(240));
        await tester.tap(toggle);
        await tester.pump();
        final task = _key('focus_task_row_t0');
        final next = rest ? _key('break_skip') : pause;
        expect(
          tester.getTopLeft(task).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(ring).dy),
        );
        expect(
          tester.getBottomLeft(task).dy,
          lessThanOrEqualTo(tester.getTopLeft(next).dy),
        );
        expect(task.hitTestable(), findsOneWidget);
        expect(tester.getRect(finish), finishBefore);
        expect(_scroll(tester).position.maxScrollExtent, closeTo(0, .1));
        expect(tester.getSize(ring), ringSize);
        await tester.tap(task);
        await tester.pump();
        expect(progress.isStepCompleted('t0'), isTrue);
        expect(tester.getSize(ring), ringSize);
        await tester.tap(pause);
        await tester.pump();
        expect(tester.getSize(ring), ringSize);
        expect(tester.getRect(finish), finishBefore);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('FOC04 API: marcar tarea no compacta el reloj al sincronizar', (
    tester,
  ) async {
    _viewport(tester, const Size(412, 915));
    SharedPreferences.setMockInitialValues({});
    final server = _DelayedTaskServer();
    addTearDown(() {
      if (!server.taskGate.isCompleted) server.taskGate.complete();
    });
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(withTask: true));
    await tester.pumpWidget(
      _app(
        EunoraFocusTimerPage(
          plan: h.sessions.plan,
          progress: h.sessions.progress(),
          sessions: h.sessions,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(_key('focus_tasks_toggle'));
    await tester.pump();
    final ring = _key('focus_session_ring');
    final finish = _key('focus_finish');
    final before = tester.getRect(ring);
    final finishBefore = tester.getRect(finish);
    await tester.tap(_key('focus_task_row_$taskId'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(server.taskUpdateStarted, isTrue);
    expect(h.sessions.busy, isTrue);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(tester.getRect(ring), before);
    expect(tester.getRect(finish), finishBefore);
    server.taskGate.complete();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(server.taskCompleted, isTrue);
    expect(h.sessions.busy, isFalse);
    expect(tester.getRect(ring), before);
    expect(tester.getRect(finish), finishBefore);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
