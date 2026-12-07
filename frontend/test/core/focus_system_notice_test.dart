import 'dart:async';
import 'dart:convert';

import 'package:eunora/core/reminders/focus_system_notice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

import 'api_focus_sessions_test.dart' show FocusHarness, FocusServer, focusPlan;

class AlertPolicyFocusServer extends FocusServer {
  @override
  Future<http.Response> send(http.Request request) async {
    if (request.url.path.endsWith('/intervention-preferences')) {
      return response({
        'notifications_enabled': false,
        'time_zone': 'America/Santiago',
        'quiet_start': '23:00:00',
        'quiet_end': '07:00:00',
      });
    }
    return super.send(request);
  }
}

class DelayedFocusServer extends FocusServer {
  DelayedFocusServer(this.action);
  final String action;
  final arrived = Completer<void>();
  final release = Completer<void>();

  @override
  Future<http.Response> send(http.Request request) async {
    final body = request.body.isEmpty ? null : jsonDecode(request.body) as Map;
    if (!arrived.isCompleted &&
        request.method == 'POST' &&
        ((action == 'start' && request.url.path.endsWith('/focus-sessions')) ||
            (request.url.path.endsWith('/events') &&
                body?['action'] == action))) {
      arrived.complete();
      await release.future;
    }
    return super.send(request);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('session alerts are configured before starting even when general reminders are disabled', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(FocusSystemNotice.channel, (call) async {
      calls.add(call);
      return {'supported': true, 'applied': true};
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(FocusSystemNotice.channel, null),
    );
    final h = FocusHarness(AlertPolicyFocusServer());
    final notice = FocusSystemNotice(h.sessions)..attach();
    addTearDown(notice.detach);
    await h.sessions.start(focusPlan());
    final policyIndex = calls.indexWhere((call) => call.method == 'settings');
    final prepareIndex = calls.indexWhere((call) => call.method == 'prepare');
    expect(policyIndex, greaterThanOrEqualTo(0));
    expect(policyIndex, lessThan(prepareIndex));
    final policy = calls[policyIndex].arguments as Map;
    expect(policy['enabled'], true);
    expect(policy['start'], '23:00:00');
    expect(policy['end'], '07:00:00');
    await h.sessions.finish();
    await h.local.write('reminders', 'settings', {'focus': false});
    await h.sessions.startFresh(focusPlan());
    expect(
      (calls.lastWhere((call) => call.method == 'settings').arguments
          as Map)['enabled'],
      false,
    );
  });
  test('system notice follows confirmed focus, pause, resume and finish without usage consent', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(FocusSystemNotice.channel, (call) async {
          calls.add(call);
          return {'supported': true, 'applied': true};
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(FocusSystemNotice.channel, null),
    );
    final h = FocusHarness(FocusServer());
    final notice = FocusSystemNotice(h.sessions)..attach();
    addTearDown(notice.detach);
    Future<void> flush() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    await flush();
    expect(
      calls,
      isEmpty,
    ); // Do not erase a native journal before local restore.
    await h.sessions.start(focusPlan());
    await flush();
    final active = calls.last.arguments as Map;
    expect(active['active'], true);
    expect(active['phase'], 'work');
    expect(active['paused'], false);
    expect(
      active['end'],
      h.server.time.add(const Duration(minutes: 30)).millisecondsSinceEpoch,
    );
    notice.changed();
    await notice.stop();
    await flush();
    expect(
      (calls.last.arguments as Map)['active'],
      false,
      reason: 'A queued update cannot resurrect a notice after cancellation',
    );
    await h.sessions.event('pause');
    await flush();
    expect((calls.last.arguments as Map)['paused'], true);
    await h.sessions.event('resume');
    await flush();
    expect((calls.last.arguments as Map)['paused'], false);
    await h.sessions.finish();
    await flush();
    expect((calls.last.arguments as Map)['active'], false);
    expect(
      h.server.requests.any((r) => r.url.path.contains('usage-metrics')),
      false,
    );
  });
  test('rest notice uses rest elapsed time across pause and resume', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(FocusSystemNotice.channel, (call) async {
          calls.add(call);
          return {'supported': true, 'applied': true};
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(FocusSystemNotice.channel, null),
    );
    final h = FocusHarness(FocusServer());
    final notice = FocusSystemNotice(h.sessions)..attach();
    addTearDown(notice.detach);
    Future<void> flush() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    await h.sessions.start(focusPlan(focus: 10, rest: 5));
    h.server.time = h.server.time.add(const Duration(minutes: 10));
    await h.sessions.settleDeadline();
    await flush();
    final restEnd = h.server.time.add(const Duration(minutes: 5));
    final rest = calls.last.arguments as Map;
    expect(rest['active'], true);
    expect(rest['phase'], 'rest');
    expect(rest['paused'], false);
    expect(rest['end'], restEnd.millisecondsSinceEpoch);

    h.server.time = h.server.time.add(const Duration(minutes: 2));
    notice.changed();
    await flush();
    expect(
      (calls.last.arguments as Map)['end'],
      restEnd.millisecondsSinceEpoch,
    );

    await h.sessions.event('pause');
    await flush();
    expect((calls.last.arguments as Map)['paused'], true);
    expect(
      (calls.last.arguments as Map)['end'],
      restEnd.millisecondsSinceEpoch,
    );

    h.server.time = h.server.time.add(const Duration(minutes: 20));
    await h.sessions.event('resume');
    await flush();
    final resumed = calls.last.arguments as Map;
    expect(resumed['active'], true);
    expect(resumed['phase'], 'rest');
    expect(resumed['paused'], false);
    expect(
      resumed['end'],
      h.server.time.add(const Duration(minutes: 3)).millisecondsSinceEpoch,
    );
    expect(h.sessions.workElapsed, const Duration(minutes: 10));
    expect(h.sessions.restElapsed, const Duration(minutes: 2));
  });
  for (final action in ['start', 'resume']) {
    test('notice waits for Android and preserves delayed $action confirmation', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = <MethodCall>[];
      final prepared = Completer<Map<String, dynamic>>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(FocusSystemNotice.channel, (call) async {
            calls.add(call);
            if (call.method == 'prepare') return prepared.future;
            return {'supported': true, 'applied': true};
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(FocusSystemNotice.channel, null),
      );
      final server = DelayedFocusServer(action);
      final h = FocusHarness(server);
      final notice = FocusSystemNotice(h.sessions)..attach();
      addTearDown(notice.detach);
      Future<void> flush() async {
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      await flush();
      final start = h.sessions.start(focusPlan());
      await flush();
      expect(calls.any((call) => call.method == 'prepare'), true);
      expect(server.arrived.isCompleted, false);
      expect(
        server.session,
        isNull,
        reason: 'Wait for Android before sending the start.',
      );
      prepared.complete({'supported': true, 'applied': true});
      if (action == 'resume') {
        await start;
        await h.sessions.event('pause');
        await flush();
      }
      final operation = action == 'start' ? start : h.sessions.event('resume');
      await server.arrived.future;
      await flush();
      final pendingIndex = calls.length;
      expect(calls.last.method, action == 'start' ? 'prepare' : 'journal');
      // Leaving the app does not issue a stop. Native coverage of the lifecycle
      // and this channel is in FocusOngoingAndroidTest.
      server.time = server.time.add(const Duration(seconds: 2));
      server.release.complete();
      await operation;
      await flush();
      expect(h.sessions.pending, false);
      expect(h.sessions.phase, 'work');
      final updates = calls.skip(pendingIndex).toList();
      expect(
        updates.where(
          (call) =>
              call.method == 'sync' &&
              (call.arguments as Map)['active'] == false,
        ),
        isEmpty,
      );
      expect(updates.last.method, 'sync');
      expect((updates.last.arguments as Map)['active'], true);
      expect((updates.last.arguments as Map)['paused'], false);
    });
  }

  test(
    'a rejected start removes the provisional notice and keeps its journal',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(FocusSystemNotice.channel, (call) async {
            calls.add(call);
            return {'supported': true, 'applied': true};
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(FocusSystemNotice.channel, null),
      );
      final server = FocusServer()..rejectStart = 422;
      final h = FocusHarness(server);
      final notice = FocusSystemNotice(h.sessions)..attach();
      addTearDown(notice.detach);
      await h.sessions.start(focusPlan());
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(calls.any((call) => call.method == 'prepare'), true);
      expect(calls.last.method, 'sync');
      expect((calls.last.arguments as Map)['active'], false);
      expect(h.sessions.startConfirmed, false);
      expect(h.sessions.pending, true);
    },
  );

  test('start is not sent if Android cannot prepare the notice', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          FocusSystemNotice.channel,
          (call) async => {'supported': true, 'applied': false},
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(FocusSystemNotice.channel, null),
    );
    final server = FocusServer();
    final h = FocusHarness(server);
    final notice = FocusSystemNotice(h.sessions)..attach();
    addTearDown(notice.detach);
    await h.sessions.start(focusPlan());
    expect(
      server.requests.where(
        (request) =>
            request.method == 'POST' &&
            request.url.path.endsWith('/focus-sessions'),
      ),
      isEmpty,
    );
    expect(h.sessions.pending, true);
    expect(h.sessions.startConfirmed, false);
    expect(h.sessions.error, isNotNull);
  });
}
