import 'dart:async';
import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/core/api/operations_page.dart';
import 'package:eunora/features/goals/domain/goals_data.dart';
import 'package:eunora/features/messages_interventions/domain/messages_interventions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;
import 'api_product_p06_test.dart' show ProductServer;
import 'local_reminders_p15_test.dart' show ReminderServer;

class DurableServer {
  final messages = <String, Json>{};
  final events = <String, Json>{};
  final requests = <http.Request>[];
  final product = ProductServer();
  bool offline = false,
      loseMessage = false,
      loseConsent = false,
      losePatch = false,
      loseDeletion = false,
      loseRevocation = false;
  bool activeConsent = false;
  String profile = 'owner';
  int? failure;
  DateTime time = DateTime.utc(2026, 11, 12, 12);
  Completer<void>? gate, entered;
  http.Response reply(Object? body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json', 'retry-after': '30'},
  );
  Future<http.Response> send(http.Request r) async {
    requests.add(r);
    final path = r.url.path.replaceFirst('/api/v1/', '');
    if (offline) throw http.ClientException('offline');
    if (path == 'sessions/anonymous') {
      return reply({'profile_id': profile}, 201);
    }
    if (path == 'sessions/me') {
      if (r.method == 'DELETE' && loseRevocation) {
        loseRevocation = false;
        throw http.ClientException('lost revocation response');
      }
      return reply({'id': profile});
    }
    if (path.startsWith('goals') || path.startsWith('habits')) {
      return product.send(r);
    }
    if (path == 'personal-messages' && r.method == 'POST') {
      entered?.complete();
      await gate?.future;
      if (failure != null) return reply({}, failure!);
      final body = jsonDecode(r.body) as Json;
      final id = body['client_message_id'] as String;
      final row = messages.putIfAbsent(
        id,
        () => {'id': id, ...body, 'updated_at': time.toIso8601String()},
      );
      if (loseMessage) {
        loseMessage = false;
        throw http.ClientException('lost acknowledgement');
      }
      return reply(row, 201);
    }
    if (path == 'personal-messages') return reply(messages.values.toList());
    if (path.startsWith('personal-messages/')) {
      final row = messages[path.split('/').last];
      if (row == null) return reply({}, 404);
      if (r.method == 'GET') return reply(row);
      if (r.headers['If-Match'] != '"${row['updated_at']}"') {
        return reply({}, 409);
      }
      if (r.method == 'DELETE') {
        messages.remove(row['id']);
        return http.Response('', 204);
      }
      row.addAll(jsonDecode(r.body) as Json);
      time = time.add(const Duration(seconds: 1));
      row['updated_at'] = time.toIso8601String();
      if (losePatch) {
        losePatch = false;
        throw http.ClientException('lost patch');
      }
      return reply(row);
    }
    if (path == 'privacy/consents') {
      return reply([
        {
          'consent_type': 'usage_metrics_processing',
          'is_active': activeConsent,
          'is_current': true,
          'required_notice_version': 'usage-v1',
          'last_action': events.isEmpty ? null : events.values.last['action'],
        },
      ]);
    }
    if (path == 'privacy/consent-events') {
      if (failure != null) return reply({}, failure!);
      final body = jsonDecode(r.body) as Json;
      final id = body['client_event_id'] as String;
      if (!events.containsKey(id)) {
        events[id] = {'id': id, ...body};
        activeConsent = body['action'] == 'granted';
      }
      if (loseConsent) {
        loseConsent = false;
        throw http.ClientException('lost consent');
      }
      return reply(events[id], 201);
    }
    if (path == 'profiles/me' && r.method == 'DELETE') {
      if (loseDeletion) throw http.ClientException('lost deletion response');
      return reply({}, 200);
    }
    throw StateError('Unexpected ${r.method} $path');
  }
}

class DurableHarness {
  DurableHarness(this.server, {MemoryCredentials? credentials}) {
    this.credentials = credentials ?? MemoryCredentials();
    final transport = ApiTransport(
      baseUrl: 'http://durable/api/v1',
      client: MockClient(server.send),
    );
    api = ApiClient(transport, AnonymousSessions(transport, this.credentials));
    queue = DurableOperations(api, now: () => server.time);
    local = LocalContent(api);
    messages = ApiMessagesRepository(api, local);
    goals = ApiGoalsRepository(api, local);
    settings = ApiSettings(api);
  }
  final DurableServer server;
  late final MemoryCredentials credentials;
  late final ApiClient api;
  late final DurableOperations queue;
  late final LocalContent local;
  late final ApiMessagesRepository messages;
  late final ApiGoalsRepository goals;
  late final ApiSettings settings;
  Future<void> connect() async {
    await api.sessions.connect();
  }

  Future<void> retry() async {
    server.time = server.time.add(const Duration(minutes: 10));
    await queue.retryAll();
  }
}

EunoraMessage message([String id = 'local-message']) => EunoraMessage(
  id: id,
  text: 'My reminder',
  triggers: {EunoraMessageTrigger.home},
  active: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<DurableHarness> setup() async {
    final h = DurableHarness(DurableServer());
    await h.connect();
    addTearDown(h.queue.dispose);
    return h;
  }

  test('offline creation survives restart and a lost message response without duplicates', () async {
    final h = await setup();
    h.server.offline = true;
    await expectLater(
      h.messages.saveMessage(message()),
      throwsA(isA<ApiException>()),
    );
    expect(h.queue.entries.single['state'], 'pending');
    expect(h.server.messages, isEmpty);
    h.server.offline = false;
    h.server.loseMessage = true;
    final restored = DurableHarness(h.server, credentials: h.credentials);
    addTearDown(restored.queue.dispose);
    await restored.connect();
    await restored.retry();
    expect(h.server.messages.length, 1);
    expect(restored.queue.entries.single['state'], 'pending');
    final first = h.server.requests
        .where(
          (r) => r.method == 'POST' && r.url.path.endsWith('personal-messages'),
        )
        .last
        .body;
    await restored.retry();
    expect(h.server.messages.length, 1);
    expect(restored.queue.entries.single['state'], 'confirmed');
    final last = h.server.requests
        .where(
          (r) => r.method == 'POST' && r.url.path.endsWith('personal-messages'),
        )
        .last
        .body;
    expect(first, last);
    await restored.messages.saveMessage(
      message(),
    ); // same UI identity cannot create a second row
    expect(h.server.messages.length, 1);
  });

  test('goal and children resume ordered HTTP checkpoints with private labels local', () async {
    final h = await setup();
    final goal = EunoraGoal(
      id: 'draft',
      title: 'PRIVATE GOAL',
      category: GoalCategory.study,
      duration: GoalDuration.noDate,
      steps: [const GoalStep(id: 'step', title: 'PRIVATE TASK')],
    );
    h.server.offline = true;
    await expectLater(h.goals.saveGoal(goal), throwsA(isA<ApiException>()));
    expect(h.server.product.goals, isEmpty);
    h.server.offline = false;
    h.server.product.loseResponse = 'tasks';
    await h.retry();
    expect(h.server.product.goals.length, 1);
    expect(h.server.product.tasks.length, 1);
    final restored = DurableHarness(h.server, credentials: h.credentials);
    addTearDown(restored.queue.dispose);
    await restored.connect();
    await restored.retry();
    expect(restored.queue.entries.single['state'], 'confirmed');
    expect(h.server.product.goals.length, 1);
    expect(h.server.product.tasks.length, 1);
    final sends = h.server.requests.where(
      (r) => r.method == 'POST' && !r.url.path.contains('/sessions/'),
    );
    expect(sends.map((r) => r.body).join(), isNot(contains('PRIVATE')));
    final loaded = await restored.goals.loadGoals();
    expect(loaded.single.title, 'PRIVATE GOAL');
    expect(loaded.single.steps.single.title, 'PRIVATE TASK');
  });

  for (final status in [401, 403, 409, 422, 429, 500]) {
    test(
      'HTTP $status remains visible and preserves exact pending content',
      () async {
        final h = await setup();
        h.server.failure = status;
        await expectLater(
          h.messages.saveMessage(message()),
          throwsA(isA<ApiException>()),
        );
        expect(
          h.queue.entries.single['state'],
          status == 401
              ? 'auth'
              : [403, 409, 422].contains(status)
              ? 'blocked'
              : 'pending',
        );
        final before = h.server.requests.last.body;
        h.server.failure = null;
        if (status == 401) await h.api.sessions.connect();
        if (status == 429) {
          final count = h.server.requests.length;
          await h.queue.retryAll();
          expect(h.server.requests.length, count);
        }
        h.server.time = h.server.time.add(const Duration(minutes: 10));
        await h.queue.retryAll(id: h.queue.entries.single['id'] as String);
        expect(h.queue.entries.single['state'], 'confirmed');
        expect(h.server.requests.last.body, before);
      },
    );
  }

  test(
    'lost PATCH response becomes a conflict instead of repeating a stale edit',
    () async {
      final h = await setup();
      await h.messages.saveMessage(message());
      final id = h.server.messages.keys.single;
      h.server.losePatch = true;
      await expectLater(
        h.messages.setMessageActive(messageId: id, active: false),
        throwsA(isA<ApiException>()),
      );
      await h.retry();
      expect(h.queue.entries.last['state'], 'blocked');
      expect(h.queue.entries.last['http_status'], 409);
      expect(h.server.messages[id]!['active'], false);
    },
  );

  test(
    'personal message removal uses its real DELETE and refreshes listeners',
    () async {
      final h = await setup();
      await h.messages.saveMessage(message());
      await h.messages.saveMessage(
        const EunoraMessage(
          id: 'other-message',
          text: 'Otro mensaje',
          triggers: {EunoraMessageTrigger.home},
          active: false,
        ),
      );
      final messages = await h.messages.loadMessages();
      final id = messages.firstWhere((m) => m.text == 'My reminder').id;
      final version = h.server.messages[id]!['updated_at'];
      var changes = 0;
      h.messages.addListener(() => changes++);
      await h.messages.deleteMessage(id);
      final request = h.server.requests.singleWhere(
        (r) =>
            r.method == 'DELETE' &&
            r.url.path.endsWith('/personal-messages/$id'),
      );
      expect(request.headers['If-Match'], '"$version"');
      expect(request.headers['Authorization'], startsWith('Bearer bd_'));
      expect(h.server.messages.containsKey(id), isFalse);
      expect((await h.messages.loadMessages()).single.text, 'Otro mensaje');
      expect(changes, 1);
      expect(h.queue.entries.last['kind'], 'message.delete');
      expect(h.queue.entries.last['state'], 'confirmed');
    },
  );

  test('a missing DELETE is retained as 404 rather than confirmed', () async {
    final h = await setup();
    await expectLater(
      h.messages.deleteMessage('missing'),
      throwsA(isA<ApiException>()),
    );
    expect(h.queue.entries.single['state'], 'blocked');
    expect(h.queue.entries.single['http_status'], 404);
  });

  test('agenda day and range preserve original versions of items, tasks and habits', () async {
    final h = await setup();
    final version = h.server.time.toIso8601String();
    final day = <String, dynamic>{
      'scheduled_items': [
        {
          'id': 'item',
          'updated_at': version,
          'task': {'id': 'task', 'goal_id': 'goal', 'updated_at': version},
        },
      ],
      'flexible_habits': [
        {'id': 'habit', 'updated_at': version},
      ],
      'unplanned_tasks': [
        {'id': 'unplanned', 'goal_id': 'goal', 'updated_at': version},
      ],
    };
    for (final path in [
      'agenda/day?date=2026-11-12',
      'agenda/range?from=2026-11-12',
    ]) {
      await h.queue.rememberVersions(
        'owner',
        'GET',
        path,
        path.startsWith('agenda/range')
            ? {
                'days': [day],
              }
            : day,
      );
    }
    h.queue.register('verify.versions', (_) async {});
    await h.queue.run('verify.versions', {});
    expect(h.queue.entries.single['baseline_versions'], {
      'agenda/items/item': version,
      'goals/goal/tasks/task': version,
      'goals/goal/tasks/unplanned': version,
      'habits/habit': version,
    });
  });

  test(
    'a handler preflight cannot replace the submitted resource version',
    () async {
      final h = await setup();
      await h.messages.saveMessage(message());
      final id = h.server.messages.keys.single;
      h.queue.register('message.edit', (p) async {
        await h.api.request('GET', 'personal-messages/$id');
        await h.api.request(
          'PATCH',
          'personal-messages/$id',
          body: {'active': false},
        );
      });
      h.server.offline = true;
      await expectLater(
        h.queue.run('message.edit', {}),
        throwsA(isA<ApiException>()),
      );
      h.server.messages[id]!['updated_at'] = h.server.time
          .add(const Duration(seconds: 10))
          .toIso8601String();
      h.server.offline = false;
      await h.retry();
      expect(h.queue.entries.last['http_status'], 409);
      expect(h.server.messages[id]!['active'], true);
    },
  );

  test('an offline edit retains its original version across restart', () async {
    final h = await setup();
    await h.messages.saveMessage(message());
    final id = h.server.messages.keys.single;
    h.server.offline = true;
    await expectLater(
      h.messages.setMessageActive(messageId: id, active: false),
      throwsA(isA<ApiException>()),
    );
    // Another client edits the resource while this operation is offline.
    h.server.messages[id]!['updated_at'] = h.server.time
        .add(const Duration(seconds: 10))
        .toIso8601String();
    h.server.offline = false;
    final restored = DurableHarness(h.server, credentials: h.credentials);
    addTearDown(restored.queue.dispose);
    await restored.connect();
    await restored.retry();
    expect(restored.queue.entries.last['state'], 'blocked');
    expect(restored.queue.entries.last['http_status'], 409);
    expect(h.server.messages[id]!['active'], true);
  });

  test(
    'revocation cancels an old pending grant and cannot regrant it later',
    () async {
      final h = await setup();
      h.server.loseConsent = true;
      await expectLater(
        h.settings.setConsent(
          'usage_metrics_processing',
          true,
          noticeVersion: 'usage-v1',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(h.server.activeConsent, true);
      await h.settings.setConsent(
        'usage_metrics_processing',
        false,
        noticeVersion: 'usage-v1',
      );
      expect(h.server.activeConsent, false);
      await h.retry();
      expect(h.server.activeConsent, false);
      expect(h.server.events.length, 2);
      expect(h.queue.entries.any((e) => e['state'] == 'cancelled'), true);
    },
  );

  test(
    'revocation of the session stops an in-flight command and all later sends',
    () async {
      final h = await setup();
      h.server.entered = Completer<void>();
      h.server.gate = Completer<void>();
      final send = h.messages.saveMessage(message());
      final failed = expectLater(send, throwsA(isA<ApiException>()));
      await h.server.entered!.future;
      await h.queue.stop();
      h.server.gate!.complete();
      await failed;
      final count = h.server.requests.length;
      await h.retry();
      expect(h.server.requests.length, count);
      expect(h.queue.stopped, true);
    },
  );

  test('profile change never replays another owner pending payload', () async {
    final h = await setup();
    h.server.offline = true;
    await expectLater(
      h.messages.saveMessage(message()),
      throwsA(isA<ApiException>()),
    );
    h.server.offline = false;
    await h.api.sessions.forgetDeletedProfile();
    h.server.profile = 'other';
    await h.api.sessions.connect();
    await h.retry();
    expect(h.server.messages, isEmpty);
    expect(h.queue.entries, isEmpty);
    final keys = (await SharedPreferences.getInstance()).getKeys();
    expect(keys.any((k) => k.endsWith('.owner')), true);
  });

  test('session revocation can finish after a lost response with the queue stopped', () async {
    final h = await setup();
    h.server.loseRevocation = true;
    await expectLater(h.api.sessions.revoke(), throwsA(isA<ApiException>()));
    await h.api.sessions.revoke();
    expect(h.api.sessions.canStartNew, true);
    expect(h.queue.stopped, true);
    expect(h.server.requests.where((r) => r.method == 'DELETE').length, 2);
  });

  test(
    'a persisted pending consent revocation prevents reminders being restored',
    () async {
      final h = ReminderServer();
      final queue = DurableOperations(h.api);
      addTearDown(queue.dispose);
      addTearDown(h.controller.dispose);
      await h.start();
      expect(h.native.current, isNotNull);
      h.beforeConsents = () async {
        throw http.ClientException('preflight offline');
      };
      await expectLater(
        ApiSettings(h.api).setConsent(
          'usage_metrics_processing',
          false,
          noticeVersion: 'usage-v1',
        ),
        throwsA(isA<ApiException>()),
      );
      h.beforeConsents = null;
      // The network is healthy again, but the revocation is not confirmed yet.
      await h.controller.refresh();
      expect(h.native.current, isNull);
      final restored = DurableOperations(h.api);
      addTearDown(restored.dispose);
      expect(
        restored.entries,
        isEmpty,
      ); // No in-memory journal from the old process.
      await h.controller.refresh();
      expect(h.native.current, isNull);
    },
  );

  test(
    'a lost profile deletion response keeps the queue stopped after restart',
    () async {
      final h = await setup();
      h.server.offline = true;
      await expectLater(
        h.messages.saveMessage(message()),
        throwsA(isA<ApiException>()),
      );
      h.server.offline = false;
      h.server.loseDeletion = true;
      await expectLater(
        h.api.request('DELETE', 'profiles/me'),
        throwsA(isA<ApiException>()),
      );
      final restored = DurableHarness(h.server, credentials: h.credentials);
      addTearDown(restored.queue.dispose);
      await restored.connect();
      final sends = h.server.requests.length;
      await restored.retry();
      expect(restored.queue.stopped, true);
      expect(h.server.requests.length, sends);
      expect(h.server.messages, isEmpty);
    },
  );

  test(
    'background reads do not become checkpoints of a product intent',
    () async {
      final h = await setup();
      h.api.afterReminderWrite =
          ({required bool success, required bool mutation}) {
            if (success) unawaited(h.api.request('GET', 'personal-messages'));
          };
      await h.messages.saveMessage(message());
      await Future<void>.delayed(Duration.zero);
      expect((h.queue.entries.single['requests'] as List).length, 1);
    },
  );

  testWidgets(
    'pending screen shows status without private payload or fake success',
    (tester) async {
      final h = await setup();
      h.server.offline = true;
      await expectLater(
        h.messages.saveMessage(message()),
        throwsA(isA<ApiException>()),
      );
      await tester.pumpWidget(
        MaterialApp(home: OperationsPage(operations: h.queue)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pendiente de confirmación'), findsOneWidget);
      expect(find.text('My reminder'), findsNothing);
      expect(find.text('Confirmada'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
