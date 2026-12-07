import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_focus_preparation.dart';
import 'package:eunora/core/api/api_agenda_store.dart';
import 'package:eunora/core/api/api_focus_sessions.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/focus/domain/focus_preparation.dart';
import 'package:eunora/features/focus/domain/focus_session_plan.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

const sessionId = '00000000-0000-4000-8000-000000000001';
const activityId = '00000000-0000-4000-8000-000000000002';
const goalId = '00000000-0000-4000-8000-000000000003';
const taskId = '00000000-0000-4000-8000-000000000004';

FocusSessionPlan focusPlan({
  bool withTask = false,
  int focus = 30,
  int rest = 5,
}) => FocusSessionPlan(
  preparation: FocusPreparation(
    activity: withTask
        ? AgendaActivity(
            id: activityId,
            startsAt: DateTime.utc(2026),
            title: 'Título privado',
            category: AgendaCategory.study,
            completed: false,
          )
        : null,
    goalId: withTask ? goalId : null,
    steps: withTask
        ? const [FocusStep(id: taskId, title: 'Tarea privada')]
        : const [],
    suggestedFocusMinutes: focus,
    suggestedBreakMinutes: rest,
  ),
  focusMinutes: focus,
  breakMinutes: rest,
  quietNotificationsRequested: false,
  message: 'Mensaje privado',
);

/// Stateful wire fake: checks owner headers and exact replay bodies, rather than
/// replacing the repository, journal or elapsed-time calculation under test.
class FocusServer {
  String profile = 'profile';
  int? authStatus;
  int? rejectStart;
  int? lookupStatus;
  int? activeStatus;
  DateTime time = DateTime.utc(2026, 11, 7, 10);
  bool offline = false;
  String? loseResponse;
  int? rejectEvent;
  Json? session;
  int _sessionCount = 0;
  String get _currentSessionId => session?['id'] as String? ?? sessionId;
  final events = <Json>[];
  final requests = <http.Request>[];
  final replayBodies = <String, String>{};
  final replayEvents = <String, Json>{};
  bool taskCompleted = false;

  http.Response response(Object value, [int status = 200]) => http.Response(
    jsonEncode(value),
    status,
    headers: {'content-type': 'application/json'},
  );

  Json get current {
    var seconds = 0;
    for (var i = 0; i < events.length; i++) {
      if (events[i]['phase_after'] != 'work') continue;
      final end = i + 1 < events.length
          ? DateTime.parse(events[i + 1]['occurred_at'] as String)
          : time;
      seconds += end
          .difference(DateTime.parse(events[i]['occurred_at'] as String))
          .inSeconds;
    }
    return {...session!, 'effective_duration_seconds': seconds};
  }

  Future<http.Response> send(http.Request request) async {
    requests.add(request);
    if (offline) throw http.ClientException('offline');
    final path = request.url.path.replaceFirst('/api/v1/', '');
    if (path == 'sessions/anonymous') {
      return response({'profile_id': profile}, 201);
    }
    expect(request.headers['Authorization'], startsWith('Bearer bd_'));
    if (path == 'sessions/me') {
      return response({'id': profile}, authStatus ?? 200);
    }
    if (path == 'profiles/me/intervention-preferences' &&
        request.method == 'GET') {
      return response({
        'notifications_enabled': false,
        'time_zone': 'UTC',
        'quiet_start': null,
        'quiet_end': null,
      });
    }
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    if (path == 'focus-sessions' && request.method == 'POST') {
      if (rejectStart != null) return response({}, rejectStart!);
      final key = body['client_focus_id'] as String;
      if (replayBodies.containsKey(key)) {
        expect(request.body, replayBodies[key]);
        return response(current);
      }
      expect(session == null || session!['phase'] == 'ended', isTrue);
      _sessionCount++;
      events.clear();
      replayBodies[key] = request.body;
      session = {
        ...body,
        'id': _sessionCount == 1
            ? sessionId
            : '00000000-0000-4000-8000-${(_sessionCount + 100).toString().padLeft(12, '0')}',
        'started_at': time.toIso8601String(),
        'ended_at': null,
        'outcome': 'active',
        'phase': 'work',
        'timing_version': 'focus-v1',
      };
      events.add({
        'id': 'event-0',
        'client_event_id': key,
        'action': 'start',
        'phase_after': 'work',
        'occurred_at': time.toIso8601String(),
        'sequence': 0,
      });
      if (loseResponse == 'start') {
        loseResponse = null;
        throw http.ClientException('lost');
      }
      return response(current, 201);
    }
    if (path == 'focus-sessions/active') {
      if (activeStatus != null) return response({}, activeStatus!);
      return session == null || session!['outcome'] != 'active'
          ? response({}, 404)
          : response(current);
    }
    if (path == 'focus-sessions/$_currentSessionId') return response(current);
    if (path == 'focus-sessions/$_currentSessionId/events' &&
        request.method == 'GET') {
      return response(events);
    }
    if (path == 'focus-sessions/$_currentSessionId/events' &&
        request.method == 'POST') {
      if (rejectEvent != null) return response({}, rejectEvent!);
      final key = body['client_event_id'] as String;
      if (replayEvents.containsKey(key)) {
        expect(request.body, replayBodies[key]);
        return response(replayEvents[key]!);
      }
      final phase = switch ((session!['phase'], body['action'])) {
        ('work', 'pause') => 'paused_work',
        ('paused_work', 'resume') => 'work',
        ('work', 'start_rest') => 'rest',
        ('rest', 'pause') => 'paused_rest',
        ('paused_rest', 'resume') => 'rest',
        ('rest', 'end_rest') => 'work',
        _ => throw StateError('Invalid wire transition: $body / $session'),
      };
      final at = DateTime.parse(body['occurred_at'] as String);
      expect(at.isAfter(time), isFalse);
      expect(
        at.isBefore(DateTime.parse(events.last['occurred_at'] as String)),
        isFalse,
      );
      final event = {
        ...body,
        'id': 'event-${events.length}',
        'phase_after': phase,
        'sequence': events.length,
      };
      events.add(event);
      session!['phase'] = phase;
      replayBodies[key] = request.body;
      replayEvents[key] = event;
      if (loseResponse == 'event') {
        loseResponse = null;
        throw http.ClientException('lost');
      }
      return response(event, 201);
    }
    if (path == 'focus-sessions/$_currentSessionId/finish') {
      final key = body['client_finish_id'] as String;
      if (replayBodies.containsKey(key)) {
        expect(request.body, replayBodies[key]);
        return response(current);
      }
      replayBodies[key] = request.body;
      session!.addAll({
        'outcome': body['outcome'],
        'ended_at': body['ended_at'],
        'phase': 'ended',
      });
      events.add({
        ...body,
        'id': 'event-${events.length}',
        'action': body['outcome'],
        'occurred_at': body['ended_at'],
        'phase_after': 'ended',
        'sequence': events.length,
      });
      if (loseResponse == 'finish') {
        loseResponse = null;
        throw http.ClientException('lost');
      }
      return response(current);
    }
    if (path == 'goals/$goalId/tasks/$taskId' && request.method == 'PATCH') {
      taskCompleted = body['is_completed'] as bool;
      return response({'id': taskId});
    }
    if (path == 'agenda/items/$activityId') {
      return response({
        'id': activityId,
        'client_agenda_item_id': 'agenda-client',
        'goal_task_id': taskId,
      });
    }
    if (path == 'goals/$goalId') {
      return response({'id': goalId, 'client_goal_id': 'goal-client'});
    }
    if (path == 'goals') {
      return response([
        {'id': goalId, 'client_goal_id': 'goal-client'},
      ]);
    }
    if (path == 'goals/$goalId/tasks') {
      return response([
        {
          'id': taskId,
          'client_task_id': 'task-client',
          'completed_at': taskCompleted ? time.toIso8601String() : null,
        },
      ]);
    }
    if (path == 'focus-sessions') {
      if (lookupStatus != null) return response({}, lookupStatus!);
      final key = request.url.queryParameters['client_focus_id'];
      return response(
        session == null || (key != null && key != session!['client_focus_id'])
            ? []
            : [current],
      );
    }
    if (path == 'agenda/items') return response([]);
    if (path == 'agenda/day') {
      return response({
        'totals': <String, int>{},
        'scheduled_items': [],
        'unscheduled_items': [],
        'scheduled_habits': [],
        'unscheduled_habits': [],
        'flexible_habits': [],
        'unplanned_tasks': [],
      });
    }
    if (path == 'habits/daily-summary') {
      return response({'completed_habits': 0, 'total_habits': 0});
    }
    if (path == 'guiding-intentions/current') return response({}, 404);
    throw StateError('Unexpected ${request.method} $path');
  }
}

class FocusHarness {
  FocusHarness(
    this.server, {
    MemoryCredentials? credentials,
    String baseUrl = 'http://focus/api/v1',
  }) {
    this.credentials = credentials ?? MemoryCredentials();
    final transport = ApiTransport(
      baseUrl: baseUrl,
      client: MockClient(server.send),
    );
    api = ApiClient(transport, AnonymousSessions(transport, this.credentials));
    local = LocalContent(api);
    goals = ApiGoalsRepository(api, local);
    sessions = ApiFocusSessions(
      api,
      local,
      goals,
      tasks,
      now: () => server.time,
    );
  }
  final FocusServer server;
  late final MemoryCredentials credentials;
  late final ApiClient api;
  late final LocalContent local;
  late final ApiGoalsRepository goals;
  late final ApiFocusSessions sessions;
  final tasks = InMemoryFocusTaskCompletionStore();
}

class FailingFocusContent extends LocalContent {
  FailingFocusContent(super.api);
  @override
  Future<void> write(String kind, String id, Json value) async {
    if (kind == 'focus') throw StateError('disk unavailable');
    await super.write(kind, id, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'P-06 focus recovery refreshes tasks completed from another screen',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan(withTask: true));
      server.taskCompleted = true;
      final restarted = FocusHarness(server, credentials: h.credentials);
      await restarted.sessions.restore();
      expect(restarted.sessions.progress().isStepCompleted(taskId), isTrue);
      await restarted.sessions.toggleTask(taskId);
      expect(server.taskCompleted, isFalse);
      expect(restarted.sessions.phase, 'work');
    },
  );

  test(
    'review P1 stable-key lookup recovers an already finished start',
    () async {
      final server = FocusServer()..loseResponse = 'start';
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      server.time = server.time.add(const Duration(minutes: 2));
      await h.api.request(
        'PATCH',
        'focus-sessions/$sessionId/finish',
        body: {
          'client_finish_id': newClientId(),
          'outcome': 'completed',
          'ended_at': server.time.toIso8601String(),
        },
      );
      server.rejectStart = 409;
      await h.sessions.retry();
      await h.sessions.recoverServerState();
      expect(h.sessions.startConfirmed, isTrue);
      expect(h.sessions.pending, isFalse);
      expect(h.sessions.ended, isTrue);
      expect(h.sessions.workElapsed.inMinutes, 2);
    },
  );

  test('review P1 matching key with different server content cannot confirm or discard the start', () async {
    final server = FocusServer()..loseResponse = 'start';
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    server.session!['category'] = 'work';
    await expectLater(
      h.sessions.recoverServerState(),
      throwsA(isA<ApiException>()),
    );
    expect(h.sessions.startConfirmed, isFalse);
    expect(h.sessions.pending, isTrue);
    expect(h.sessions.canDiscardStart, isFalse);
  });

  test('review P1 rejected absent start requires explicit discard before another start', () async {
    final server = FocusServer()..rejectStart = 422;
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    final original =
        (await h.local.read('focus', 'session'))['pending'] as List;
    expect(h.sessions.canDiscardStart, isFalse);
    await h.sessions.recoverServerState();
    expect(h.sessions.startConfirmed, isFalse);
    expect(h.sessions.pending, isTrue);
    expect(h.sessions.canDiscardStart, isTrue);
    await expectLater(
      h.sessions.start(focusPlan()),
      throwsA(isA<ApiException>()),
    );
    expect((await h.local.read('focus', 'session'))['pending'], original);
    await h.sessions.discardRejectedStart();
    expect(h.sessions.exists, isFalse);
    expect(await h.local.read('focus', 'session'), isEmpty);
    server.rejectStart = null;
    await h.sessions.start(focusPlan());
    expect(h.sessions.startConfirmed, isTrue);
    expect(
      server.session!['client_focus_id'],
      isNot((original.first as Json)['body']['client_focus_id']),
    );
  });

  for (final status in <int?>[null, 500, 503, 429]) {
    test(
      'review P1 lookup failure $status preserves a rejected start and revokes old discard eligibility',
      () async {
        final server = FocusServer()..rejectStart = 422;
        final h = FocusHarness(server);
        await h.sessions.start(focusPlan());
        await h.sessions.recoverServerState();
        expect(h.sessions.canDiscardStart, isTrue);
        final before = (await h.local.read('focus', 'session'))['pending'];
        server.offline = status == null;
        server.lookupStatus = status;
        await expectLater(
          h.sessions.discardRejectedStart(),
          throwsA(isA<ApiException>()),
        );
        expect(h.sessions.canDiscardStart, isFalse);
        expect(h.sessions.startConfirmed, isFalse);
        expect(h.sessions.pending, isTrue);
        expect((await h.local.read('focus', 'session'))['pending'], before);
        expect(server.session, isNull);
      },
    );

    test(
      'review P1 ambiguous POST $status cannot be discarded even after an empty successful lookup',
      () async {
        final server = FocusServer();
        final h = FocusHarness(server);
        await h.api.sessions.connect();
        server.offline = status == null;
        server.rejectStart = status;
        await h.sessions.start(focusPlan());
        server.offline = false;
        await h.sessions.recoverServerState();
        expect(h.sessions.canDiscardStart, isFalse);
        expect(h.sessions.startConfirmed, isFalse);
        await expectLater(
          h.sessions.discardRejectedStart(),
          throwsA(isA<ApiException>()),
        );
        expect(h.sessions.pending, isTrue);
        expect(server.session, isNull);
      },
    );
  }

  test('review P1 definitive rejection survives restart and reconciliation failure on active lookup', () async {
    final server = FocusServer()..rejectStart = 409;
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    final restarted = FocusHarness(server, credentials: h.credentials);
    await restarted.sessions.restore();
    server.activeStatus = 500;
    await expectLater(
      restarted.sessions.recoverServerState(),
      throwsA(isA<ApiException>()),
    );
    expect(restarted.sessions.canDiscardStart, isFalse);
    expect(restarted.sessions.pending, isTrue);
    server.activeStatus = null;
    await restarted.sessions.recoverServerState();
    expect(restarted.sessions.canDiscardStart, isTrue);
  });

  test('review P1 discard rechecks the key and recovers a start committed since the absence check', () async {
    final server = FocusServer()..rejectStart = 422;
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    await h.sessions.recoverServerState();
    expect(h.sessions.canDiscardStart, isTrue);
    final op =
        ((await h.local.read('focus', 'session'))['pending'] as List).first
            as Json;
    server.rejectStart = null;
    await h.api.request('POST', 'focus-sessions', body: op['body'] as Json);
    await h.sessions.discardRejectedStart();
    expect(h.sessions.startConfirmed, isTrue);
    expect(h.sessions.exists, isTrue);
    expect(h.sessions.pending, isFalse);
    expect(server.events, hasLength(1));
  });

  test(
    'review P1 another active session cannot confirm this rejected key',
    () async {
      final server = FocusServer()..rejectStart = 409;
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      final op =
          ((await h.local.read('focus', 'session'))['pending'] as List).first
              as Json;
      server.rejectStart = null;
      await h.api.request(
        'POST',
        'focus-sessions',
        body: {...op['body'] as Json, 'client_focus_id': newClientId()},
      );
      await h.sessions.recoverServerState();
      expect(h.sessions.startConfirmed, isFalse);
      expect(h.sessions.canDiscardStart, isTrue);
      expect(h.sessions.pending, isTrue);
      await h.sessions.discardRejectedStart();
      expect(h.sessions.exists, isFalse);
      expect(server.session!['outcome'], 'active');
    },
  );

  test(
    'no-rest session closes at its first deadline and survives restoration',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan(focus: 10, rest: 0));
      server.time = server.time.add(const Duration(minutes: 24));
      await h.sessions.settleDeadline();
      expect(h.sessions.ended, isTrue);
      expect(h.sessions.completedBlocks, 1);
      expect(h.sessions.workElapsed.inMinutes, 10);
      final restarted = FocusHarness(server, credentials: h.credentials);
      await restarted.sessions.restore();
      expect(restarted.sessions.ended, isTrue);
      expect(restarted.sessions.completedBlocks, 1);
      expect(restarted.sessions.workElapsed.inMinutes, 10);
    },
  );

  test(
    'review P1 recovers a committed start by stable key after a rejected retry',
    () async {
      final server = FocusServer()..loseResponse = 'start';
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      server.rejectStart = 409;
      await h.sessions.retry();
      expect(h.sessions.blocked, isTrue);
      await h.sessions.recoverServerState();
      expect(h.sessions.startConfirmed, isTrue);
      expect(h.sessions.pending, isFalse);
      expect(server.events, hasLength(1));
    },
  );

  test('no-rest deadline excludes explicit pause time', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(focus: 10, rest: 0));
    server.time = server.time.add(const Duration(minutes: 4));
    await h.sessions.event('pause');
    server.time = server.time.add(const Duration(minutes: 3));
    await h.sessions.event('resume');
    server.time = server.time.add(const Duration(minutes: 11));
    await h.sessions.settleDeadline();
    expect(h.sessions.workElapsed.inMinutes, 10);
    expect(h.sessions.completedBlocks, 1);
    expect(h.sessions.ended, isTrue);
  });

  test('storage failure sends no focus operation and cannot claim a running session', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    final focus = ApiFocusSessions(
      h.api,
      FailingFocusContent(h.api),
      h.goals,
      h.tasks,
    );
    await expectLater(focus.start(focusPlan()), throwsA(isA<StateError>()));
    expect(focus.exists, isFalse);
    expect(server.session, isNull);
  });

  test('Home shows effective focus confirmed by API rather than wall-clock duration', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    server.time = server.time.add(const Duration(minutes: 10));
    await h.sessions.event('pause');
    server.time = server.time.add(const Duration(minutes: 5));
    await h.sessions.finish();
    final home = ApiHomeRepository(
      h.api,
      h.local,
      ApiIntentionRepository(h.api, h.local),
      agendaStore: ApiAgendaStore(h.api, h.local, goals: h.goals),
      focusSessions: h.sessions,
    );
    expect(
      (await home.loadToday()).metrics.focusDuration,
      const Duration(minutes: 10),
    );
  });

  test('lost start response reuses its UUID after process recreation; private text stays local', () async {
    final server = FocusServer()..loseResponse = 'start';
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(withTask: true));
    expect(h.sessions.pending, isTrue);
    final restored = FocusHarness(server, credentials: h.credentials);
    await restored.sessions.restore();
    expect(restored.sessions.pending, isFalse);
    expect(restored.sessions.plan.title, 'Título privado');
    expect(restored.sessions.plan.message, 'Mensaje privado');
    expect(server.events, hasLength(1));
    final starts = server.requests.where(
      (r) => r.method == 'POST' && r.url.path.endsWith('/focus-sessions'),
    );
    expect(starts, hasLength(2));
    expect(starts.first.body, starts.last.body);
    expect(starts.first.body, isNot(contains('privad')));
    expect(jsonDecode(starts.first.body)['agenda_item_id'], activityId);
  });

  test('10 work + 5 pause + 10 work survives offline restart as 1200 effective seconds', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    server.time = server.time.add(const Duration(minutes: 10));
    server.offline = true;
    await h.sessions.event('pause');
    server.time = server.time.add(const Duration(minutes: 5));
    final restarted = FocusHarness(server, credentials: h.credentials);
    await restarted.sessions.restore();
    expect(restarted.sessions.phase, 'paused_work');
    expect(restarted.sessions.workElapsed.inSeconds, 600);
    await restarted.sessions.event('resume');
    server.time = server.time.add(const Duration(minutes: 10));
    await restarted.sessions.finish();
    expect(restarted.sessions.workElapsed.inSeconds, 1200);
    expect(restarted.sessions.pending, isTrue);
    server.offline = false;
    await restarted.sessions.retry();
    expect(restarted.sessions.pending, isFalse);
    expect(server.events.map((e) => e['action']), [
      'start',
      'pause',
      'resume',
      'completed',
    ]);
    expect(server.current['effective_duration_seconds'], 1200);
  });

  for (final kind in ['event', 'finish']) {
    test(
      'lost $kind response replays once with unchanged key and timestamp',
      () async {
        final server = FocusServer();
        final h = FocusHarness(server);
        await h.sessions.start(focusPlan());
        server.time = server.time.add(const Duration(minutes: 1));
        server.loseResponse = kind;
        if (kind == 'event') {
          await h.sessions.event('pause');
        } else {
          await h.sessions.finish();
        }
        expect(h.sessions.pending, isTrue);
        server.time = server.time.add(const Duration(minutes: 1));
        final restarted = FocusHarness(server, credentials: h.credentials);
        await restarted.sessions.restore();
        expect(restarted.sessions.pending, isFalse);
        expect(server.events, hasLength(2));
        expect(restarted.sessions.workElapsed.inMinutes, 1);
      },
    );
  }

  test('recover exact work/rest boundaries without repeating', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(focus: 10, rest: 5));
    server.time = server.time.add(const Duration(minutes: 32));
    final restarted = FocusHarness(server, credentials: h.credentials);
    await restarted.sessions.restore();
    expect(restarted.sessions.workElapsed.inMinutes, 10);
    expect(restarted.sessions.totalRestElapsed.inMinutes, 5);
    expect(restarted.sessions.ended, isFalse);
    expect(restarted.sessions.awaitingNextBlockDecision, isTrue);
    expect(restarted.sessions.completedBlocks, 1);
    await restarted.sessions.retry();
    expect(restarted.sessions.completedBlocks, 1);
    expect(server.events.map((e) => e['action']), [
      'start',
      'start_rest',
      'end_rest',
      'pause',
    ]);
  });

  test(
    'FOC05 waits for a decision and repeats inside the same session',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      final plan = focusPlan(focus: 1, rest: 1);
      await h.sessions.start(plan);
      final firstId = h.sessions.activeServerId;
      server.time = server.time.add(const Duration(minutes: 3));
      await h.sessions.settleDeadline();
      expect(h.sessions.ended, isFalse);
      expect(h.sessions.awaitingNextBlockDecision, isTrue);
      expect(h.sessions.completedBlocks, 1);
      expect(h.sessions.workElapsed.inSeconds, 60);
      expect(h.sessions.totalRestElapsed.inSeconds, 60);
      await h.sessions.event('resume');
      expect(h.sessions.activeServerId, firstId);
      expect(h.sessions.phase, 'work');
      server.time = server.time.add(const Duration(minutes: 2));
      await h.sessions.settleDeadline();
      expect(h.sessions.awaitingNextBlockDecision, isTrue);
      await h.sessions.finish();
      expect(h.sessions.ended, isTrue);
      expect(h.sessions.progress().completedBlocks, 2);
      expect(h.sessions.progress().focusDuration.inSeconds, 120);
      expect(h.sessions.progress().restDuration.inSeconds, 120);
      expect(
        server.events.where((e) => e['action'] == 'completed'),
        hasLength(1),
      );
    },
  );

  test('explicit new focus replaces an undisclosed finished summary', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    final plan = focusPlan(focus: 1, rest: 1);
    await h.sessions.start(plan);
    final oldId = h.sessions.nativeSessionId;
    final oldKey = server.session!['client_focus_id'];
    server.time = server.time.add(const Duration(minutes: 2));
    await h.sessions.settleDeadline();
    expect(h.sessions.awaitingNextBlockDecision, isTrue);
    await h.sessions.finish();
    final restored = FocusHarness(server, credentials: h.credentials);
    await restored.sessions.restore();
    expect(restored.sessions.ended, isTrue);
    expect(restored.sessions.hasPendingOrActiveJournal, isFalse);
    await restored.sessions.start(plan, replaceFinished: true);
    expect(restored.sessions.nativeSessionId, isNot(oldId));
    expect(server.session!['client_focus_id'], isNot(oldKey));
    expect(restored.sessions.phase, 'work');
    expect(restored.sessions.completedBlocks, 0);
    expect(restored.sessions.workElapsed, Duration.zero);
    expect(restored.sessions.totalRestElapsed, Duration.zero);
    await expectLater(
      restored.sessions.dismiss(sessionId: oldId),
      throwsA(isA<ApiException>()),
    );
    expect(restored.sessions.phase, 'work');
  });

  test(
    'new focus preserves an unsynchronized finish until it can sync',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      final plan = focusPlan(focus: 1, rest: 1);
      await h.sessions.start(plan);
      final oldId = h.sessions.nativeSessionId;
      server.time = server.time.add(const Duration(seconds: 23));
      server.offline = true;
      await h.sessions.finish();
      expect(h.sessions.ended, isTrue);
      expect(h.sessions.pending, isTrue);
      final before = (await h.local.read('focus', 'session'))['pending'];
      await expectLater(
        h.sessions.start(plan, replaceFinished: true),
        throwsA(isA<ApiException>()),
      );
      expect((await h.local.read('focus', 'session'))['pending'], before);
      expect(h.sessions.nativeSessionId, oldId);
      server.offline = false;
      await h.sessions.start(plan, replaceFinished: true);
      expect(h.sessions.pending, isFalse);
      expect(h.sessions.nativeSessionId, isNot(oldId));
      expect(h.sessions.phase, 'work');
      expect(h.sessions.workElapsed, Duration.zero);
    },
  );

  test('fresh start closes an unfinished previous cycle and preserves its elapsed time', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    final plan = focusPlan(focus: 1, rest: 1);
    await h.sessions.start(plan);
    final oldId = h.sessions.nativeSessionId;
    server.time = server.time.add(const Duration(seconds: 23));
    await h.sessions.startFresh(plan);
    final finish = server.requests.singleWhere(
      (r) => r.url.path.endsWith('/$oldId/finish'),
    );
    final body = jsonDecode(finish.body) as Json;
    expect(body['outcome'], 'abandoned');
    expect(DateTime.parse(body['ended_at'] as String), server.time);
    expect(h.sessions.nativeSessionId, isNot(oldId));
    expect(h.sessions.phase, 'work');
    expect(h.sessions.workElapsed, Duration.zero);
    expect(h.sessions.completedBlocks, 0);
  });

  test(
    'fresh start completes the previous cycle waiting for a decision',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      final plan = focusPlan(focus: 1, rest: 1);
      await h.sessions.start(plan);
      final oldId = h.sessions.nativeSessionId;
      final deadline = server.time.add(const Duration(minutes: 2));
      server.time = deadline.add(const Duration(seconds: 30));
      await h.sessions.startFresh(plan);
      final finish = server.requests.singleWhere(
        (r) => r.url.path.endsWith('/$oldId/finish'),
      );
      final body = jsonDecode(finish.body) as Json;
      expect(body['outcome'], 'completed');
      expect(DateTime.parse(body['ended_at'] as String), server.time);
      final previous = server.requests.where(
        (r) => r.url.path.endsWith('/$oldId/events') && r.method == 'POST',
      );
      final events = previous.map((r) => jsonDecode(r.body) as Json).toList();
      expect(events.map((e) => e['action']), [
        'start_rest',
        'end_rest',
        'pause',
      ]);
      expect(DateTime.parse(events.last['occurred_at'] as String), deadline);
      expect(h.sessions.nativeSessionId, isNot(oldId));
      expect(h.sessions.workElapsed, Duration.zero);
    },
  );

  test(
    'fresh start never overwrites a previous finish pending synchronization',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      final plan = focusPlan();
      await h.sessions.start(plan);
      final oldId = h.sessions.nativeSessionId;
      server.time = server.time.add(const Duration(seconds: 23));
      server.offline = true;
      await expectLater(
        h.sessions.startFresh(plan),
        throwsA(isA<ApiException>()),
      );
      expect(h.sessions.nativeSessionId, oldId);
      expect(h.sessions.ended, isTrue);
      expect(h.sessions.pending, isTrue);
      expect(h.sessions.workElapsed.inSeconds, 23);
      server.offline = false;
      await h.sessions.startFresh(plan);
      expect(h.sessions.nativeSessionId, isNot(oldId));
      expect(h.sessions.workElapsed, Duration.zero);
      expect(h.sessions.pending, isFalse);
    },
  );

  test('explicit start cannot overwrite an active session', () async {
    final h = FocusHarness(FocusServer());
    await h.sessions.start(focusPlan());
    final id = h.sessions.nativeSessionId;
    await expectLater(
      h.sessions.start(focusPlan(), replaceFinished: true),
      throwsA(isA<ApiException>()),
    );
    expect(h.sessions.nativeSessionId, id);
    expect(h.sessions.phase, 'work');
  });

  test(
    'FOC05 native journal is imported once, even after a lost response',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan(focus: 1, rest: 1));
      final start = server.time;
      final events = [
        {
          'id': newClientId(),
          'action': 'start_rest',
          'at': start.add(const Duration(minutes: 1)).millisecondsSinceEpoch,
        },
        {
          'id': newClientId(),
          'action': 'completed',
          'at': start.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
        },
      ];
      h.sessions.nativeClock = (_) async => {'running': true, 'events': events};
      server.time = start.add(const Duration(minutes: 3, seconds: 5));
      server.loseResponse = 'event';
      await h.sessions.settleDeadline();
      expect(h.sessions.pending, true);
      await h.sessions.retry();
      expect(h.sessions.pending, false);
      expect(h.sessions.completedBlocks, 1);
      expect(h.sessions.workElapsed.inSeconds, 60);
      expect(h.sessions.totalRestElapsed.inSeconds, 60);
      expect(h.sessions.ended, isTrue);
      expect(server.events, hasLength(3));
    },
  );

  test('FOC05 retains partial work and pause excludes elapsed time', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(focus: 1, rest: 1));
    server.time = server.time.add(const Duration(seconds: 23));
    await h.sessions.event('pause');
    server.time = server.time.add(const Duration(minutes: 2));
    await h.sessions.finish();
    expect(h.sessions.workElapsed.inSeconds, 23);
    expect(h.sessions.completedBlocks, 0);
    expect(h.sessions.totalRestElapsed, Duration.zero);
  });

  test('rest pause and resume never adds work time', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(focus: 10, rest: 5));
    server.time = server.time.add(const Duration(minutes: 10));
    await h.sessions.settleDeadline();
    server.time = server.time.add(const Duration(minutes: 2));
    await h.sessions.event('pause');
    server.time = server.time.add(const Duration(minutes: 20));
    await h.sessions.event('resume');
    server.time = server.time.add(const Duration(minutes: 1));
    expect(h.sessions.restElapsed.inMinutes, 3);
    expect(h.sessions.workElapsed.inMinutes, 10);
  });

  test('409 retains conflicting operation and blocks new actions; retry is not success', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    server.rejectEvent = 409;
    await h.sessions.event('pause');
    expect(h.sessions.blocked, isTrue);
    await h.sessions.retry();
    expect(h.sessions.pending, isTrue);
    await expectLater(h.sessions.event('resume'), throwsA(isA<ApiException>()));
    await expectLater(
      h.sessions.start(focusPlan()),
      throwsA(isA<ApiException>()),
    );
    expect(server.events, hasLength(1));
  });

  test(
    'archived legacy focus keeps unknown timing and remains finishable',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      server.session!['timing_version'] = null;
      server.events.clear();
      await h.sessions.restore();
      expect(h.sessions.timingKnown, isFalse);
      expect(h.sessions.progress().durationKnown, isFalse);
      await h.sessions.finish(abandoned: true);
      expect(server.session!['outcome'], 'abandoned');
    },
  );

  test('abandoned focus can start again with identical settings', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    final plan = focusPlan(withTask: true);
    await h.sessions.start(plan);
    final oldId = h.sessions.activeServerId;
    final oldKey = server.session!['client_focus_id'];
    server.time = server.time.add(const Duration(minutes: 2));
    await h.sessions.finish(abandoned: true);
    expect(server.session!['outcome'], 'abandoned');
    expect(h.sessions.hasPendingOrActiveJournal, isFalse);
    await h.sessions.start(plan);
    expect(h.sessions.activeServerId, isNot(oldId));
    expect(server.session!['client_focus_id'], isNot(oldKey));
    expect(h.sessions.blockElapsed, Duration.zero);
    expect(h.sessions.completedBlocks, 0);
    expect(h.sessions.phase, 'work');
  });

  test('legacy abandoned journal does not reopen a finished session', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    await h.sessions.finish(abandoned: true);
    final saved = await h.local.read('focus', 'session');
    await h.local.write('focus', 'session', {...saved, 'dismissed': false});
    final restarted = FocusHarness(server, credentials: h.credentials);
    await restarted.sessions.restore();
    expect(restarted.sessions.abandoned, isTrue);
    expect(restarted.sessions.hasPendingOrActiveJournal, isFalse);
    await restarted.sessions.start(focusPlan());
    expect(restarted.sessions.phase, 'work');
  });

  test(
    'offline abandonment remains recoverable until synchronization',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      server.offline = true;
      await h.sessions.finish(abandoned: true);
      expect(h.sessions.abandoned, isTrue);
      expect(h.sessions.pending, isTrue);
      expect(h.sessions.hasPendingOrActiveJournal, isTrue);
      await expectLater(
        h.sessions.start(focusPlan()),
        throwsA(isA<ApiException>()),
      );
      server.offline = false;
      await h.sessions.retry();
      expect(server.session!['outcome'], 'abandoned');
      expect(h.sessions.pending, isFalse);
      expect(h.sessions.hasPendingOrActiveJournal, isFalse);
    },
  );

  test('completed focus does not auto-complete tasks; explicit check updates real GoalTask', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(withTask: true));
    await h.sessions.finish();
    expect(server.taskCompleted, isFalse);
    await h.sessions.toggleTask(taskId);
    expect(server.taskCompleted, isTrue);
    expect(h.sessions.progress().isStepCompleted(taskId), isTrue);
    expect(server.requests.last.body, '{"is_completed":true}');
  });

  test(
    'preparation resolves owned task, persisted title, and local message',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.api.sessions.connect();
      await h.local.write('tasks', 'task-client', {'title': 'Tarea privada'});
      final repository = ApiFocusPreparationRepository(
        h.api,
        h.local,
        h.goals,
        h.tasks,
      );
      final activity = focusPlan(withTask: true).preparation.activity!;
      await repository.saveMessage(
        activity: activity,
        message: 'Mensaje privado',
      );
      final prepared = await repository.load(activity: activity);
      expect(prepared.goalId, goalId);
      expect(prepared.steps.single.id, taskId);
      expect(prepared.steps.single.title, 'Tarea privada');
      expect(prepared.personalMessage, 'Mensaje privado');
      expect(
        server.requests.where((r) => r.method == 'POST'),
        hasLength(1),
      ); // anonymous session only
    },
  );

  test(
    'another API partition cannot restore the previous focus journal',
    () async {
      final server = FocusServer();
      final h = FocusHarness(server);
      await h.sessions.start(focusPlan());
      final other = FocusHarness(FocusServer(), baseUrl: 'http://other/api/v1');
      await other.sessions.restore();
      expect(other.sessions.exists, isFalse);
    },
  );

  test('backward clock is rejected before persisting a new event', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    server.time = server.time.subtract(const Duration(seconds: 1));
    await expectLater(h.sessions.event('pause'), throwsA(isA<ApiException>()));
    expect(h.sessions.pending, isFalse);
    expect(server.events, hasLength(1));
  });

  test('explicit conflict recovery fetches server state before discarding pending changes', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    server.rejectEvent = 409;
    await h.sessions.event('pause');
    server.offline = true;
    await expectLater(
      h.sessions.recoverServerState(),
      throwsA(isA<ApiException>()),
    );
    expect(h.sessions.pending, isTrue);
    server.offline = false;
    await h.sessions.recoverServerState();
    expect(h.sessions.pending, isFalse);
    expect(h.sessions.phase, 'work');
    expect(h.sessions.blocked, isFalse);
    expect(server.events, hasLength(1));
  });

  test('another profile on the same API does not receive the saved focus or private labels', () async {
    final h = FocusHarness(FocusServer());
    await h.sessions.start(focusPlan(withTask: true));
    final other = FocusHarness(FocusServer()..profile = 'other');
    await other.sessions.restore();
    expect(other.sessions.exists, isFalse);
    expect(await other.local.read('focus', 'session'), isEmpty);
  });

  test(
    'corrupt local journal is preserved and cannot be replaced by a new start',
    () async {
      final h = FocusHarness(FocusServer());
      await h.local.write('focus', 'session', {'version': 99});
      await expectLater(h.sessions.restore(), throwsA(isA<ApiException>()));
      await expectLater(
        h.sessions.start(focusPlan()),
        throwsA(isA<ApiException>()),
      );
      expect(await h.local.read('focus', 'session'), {'version': 99});
      expect(h.server.events, isEmpty);
    },
  );
  test('active focus and rest retain their confirmed reminder deadline after expiry', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(focus: 10, rest: 5));
    final focus = h.sessions.reminder!;
    server.time = server.time.add(const Duration(minutes: 13));
    expect(h.sessions.phase, 'work');
    expect(h.sessions.reminder, focus);
    server.time = DateTime.fromMillisecondsSinceEpoch(
      focus['at_ms'] as int,
      isUtc: true,
    );
    await h.sessions.settleDeadline();
    final rest = h.sessions.reminder!;
    server.time = server.time.add(const Duration(minutes: 8));
    expect(h.sessions.phase, 'rest');
    expect(h.sessions.reminder, rest);
    await h.sessions.event('pause');
    expect(h.sessions.reminder, isNull);
    await h.sessions.finish();
    expect(h.sessions.reminder, isNull);
  });
}
