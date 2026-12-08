import 'dart:async';
import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_interventions.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/messages_interventions/domain/messages_interventions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

const interventionId = '00000000-0000-4000-8000-000000000810';

class InterventionServer {
  DateTime time = DateTime.now().toUtc();
  final rows = <String, Json>{};
  final events = <Json>[];
  final responseBodies = <String>[];
  final feedbackBodies = <String>[];
  final requests = <http.Request>[];
  Json? feedback;
  int? failure;
  String? retryAfter;
  bool loseResponse = false, loseFeedback = false, deliverable = true;
  bool notificationsEnabled = true;
  String snapshotChannel = 'in_app';
  Duration snapshotLifetime = const Duration(seconds: 60);
  Completer<void>? readGate;
  Future<void> Function()? beforeWrite;
  InterventionServer() {
    rows[interventionId] = row(interventionId);
  }
  Json row(String id, {String status = 'pending'}) => {
    'id': id,
    'usage_metric_id': '00000000-0000-4000-8000-000000000820',
    'intention_id': null,
    'strategy_name': 'rules',
    'strategy_version': 'rules-v1',
    'reason_code': 'category_divergence',
    'score': 1.0,
    'message': 'Puedes revisar tu intención.',
    'explanation': 'La categoría observada difiere de la declarada.',
    'status': status,
    'generated_at': time.toIso8601String(),
    'responded_at': null,
    'postponed_until': null,
  };
  http.Response json(Object? body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json', 'retry-after': ?retryAfter},
  );
  bool eligible(Json row, http.Request request) =>
      deliverable &&
      (request.url.queryParameters['delivery_channel'] != 'android' ||
          notificationsEnabled) &&
      (row['status'] == 'pending' ||
          (row['status'] == 'postponed' &&
              !DateTime.parse(row['postponed_until'] as String).isAfter(time)));

  Json snapshot(Json row) {
    final due = DateTime.parse(
      row[row['status'] == 'postponed' ? 'postponed_until' : 'generated_at']
          as String,
    );
    return {
      ...row,
      'delivery': {
        'contract_version': 'intervention-delivery-v1',
        'channel': snapshotChannel,
        'checked_at': time.toIso8601String(),
        'expires_at': time.add(snapshotLifetime).toIso8601String(),
        'occurrence_key':
            'intervention:${row['id']}:${due.millisecondsSinceEpoch}',
      },
    };
  }

  Future<http.Response> send(http.Request request) async {
    requests.add(request);
    final path = request.url.path.replaceFirst('/api/v1/', '');
    if (path == 'sessions/anonymous') {
      return json({'profile_id': 'profile'}, 201);
    }
    if (path == 'sessions/me') return json({'id': 'profile'});
    expect(request.headers['Authorization'], startsWith('Bearer bd_'));
    if (path == 'interventions') {
      var result = rows.values.toList();
      if (request.url.queryParameters['deliverable_only'] == 'true') {
        result = result
            .where((row) => eligible(row, request))
            .map(snapshot)
            .toList();
      }
      return json(result);
    }
    final id = path.split('/')[1];
    final value = rows[id];
    if (value == null) return json({}, 404);
    if (request.method == 'GET') {
      await readGate?.future;
      if (path.endsWith('/responses')) {
        return json(events.where((e) => e['intervention_id'] == id).toList());
      }
      if (path.endsWith('/feedback')) return json(feedback);
      if (request.url.queryParameters['deliverable_only'] == 'true') {
        return eligible(value, request) ? json(snapshot(value)) : json({}, 404);
      }
      return json(value);
    }
    await beforeWrite?.call();
    if (path.endsWith('/responses')) responseBodies.add(request.body);
    if (path.endsWith('/feedback')) feedbackBodies.add(request.body);
    if (failure != null) return json({}, failure!);
    final body = jsonDecode(request.body) as Json;
    if (path.endsWith('/feedback')) {
      feedback = {
        ...body,
        'id': 'feedback-id',
        'intervention_id': id,
        'created_at': '2026-11-09T00:00:00Z',
      };
      if (loseFeedback) {
        loseFeedback = false;
        throw http.ClientException('lost');
      }
      return json(feedback);
    }
    final existing = events
        .where((e) => e['client_response_id'] == body['client_response_id'])
        .firstOrNull;
    if (existing != null) {
      expect(existing['action'], body['action']);
      expect(existing['postponed_until'], body['postponed_until']);
      return json(value);
    }
    if (!['pending', 'postponed'].contains(value['status']) ||
        (value['status'] == 'postponed' &&
            DateTime.parse(value['postponed_until'] as String).isAfter(time))) {
      return json({}, 409);
    }
    events.add({
      ...body,
      'id': newClientId(),
      'intervention_id': id,
      'responded_at': time.toIso8601String(),
    });
    value['status'] = body['action'];
    value['postponed_until'] = body['postponed_until'];
    value['responded_at'] = time.toIso8601String();
    if (loseResponse) {
      loseResponse = false;
      throw http.ClientException('lost');
    }
    return json(value);
  }
}

class InterventionHarness {
  InterventionHarness() {
    final transport = ApiTransport(
      baseUrl: 'http://interventions/api/v1',
      client: MockClient(server.send),
    );
    api = ApiClient(transport, AnonymousSessions(transport, credentials));
    actions = ApiInterventions(api, now: () => server.time);
    repository = ApiMessagesRepository(api, LocalContent(api));
  }
  final server = InterventionServer();
  final credentials = MemoryCredentials();
  late final ApiClient api;
  late final ApiInterventions actions;
  late final ApiMessagesRepository repository;
  Future<void> start() async {
    await api.sessions.connect();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<InterventionHarness> setup() async {
    final h = InterventionHarness();
    await h.start();
    return h;
  }

  test(
    'in-app detail requires a valid snapshot, not Android permission',
    () async {
      final h = await setup();
      h.server.notificationsEnabled = false;
      expect(await h.actions.list(deliverable: true), hasLength(1));
      expect(await h.actions.deliverableDetail(interventionId), isNotNull);
      h.server.snapshotChannel = 'android';
      expect(await h.actions.deliverableDetail(interventionId), isNull);
      h.server.snapshotChannel = 'in_app';
      h.server.snapshotLifetime = Duration.zero;
      expect(await h.actions.deliverableDetail(interventionId), isNull);
      h.server.snapshotLifetime = const Duration(seconds: 60);
      h.server.deliverable = false;
      expect(await h.actions.deliverableDetail(interventionId), isNull);
      expect(await h.actions.list(), hasLength(1));
    },
  );

  test('explicit discard requires a definitive rejection and absence of the response UUID', () async {
    final h = await setup();
    h.server.failure = 409;
    final item = (await h.actions.list()).single;
    await expectLater(
      h.actions.respond(
        item.copyWith(status: EunoraInterventionStatus.accepted),
      ),
      throwsA(isA<ApiException>()),
    );
    expect(await h.actions.canDiscardRejected(interventionId), isTrue);
    await h.actions.discardRejected(interventionId);
    expect(await h.actions.pending(interventionId), isFalse);
    h.server.failure = null;
    await h.actions.respond(
      item.copyWith(status: EunoraInterventionStatus.intentionalUse),
    );
    expect(h.server.events.single['action'], 'intentional_use');
  });

  test('network errors and later ambiguous retries never allow rejected-response discard', () async {
    final h = await setup();
    h.server.failure = 409;
    final item = (await h.actions.list()).single;
    await expectLater(
      h.actions.respond(
        item.copyWith(status: EunoraInterventionStatus.accepted),
      ),
      throwsA(isA<ApiException>()),
    );
    h.server.failure = 500;
    await expectLater(
      h.actions.retry(interventionId),
      throwsA(isA<ApiException>()),
    );
    expect(await h.actions.canDiscardRejected(interventionId), isFalse);
    await expectLater(
      h.actions.discardRejected(interventionId),
      throwsA(isA<ApiException>()),
    );
    expect(await h.actions.pending(interventionId), isTrue);
  });

  test(
    '401 preserves the pending body and credential for session recovery',
    () async {
      final h = await setup();
      h.server.failure = 401;
      final credential = h.credentials.value;
      final item = (await h.actions.list()).single;
      await expectLater(
        h.actions.respond(
          item.copyWith(status: EunoraInterventionStatus.accepted),
        ),
        throwsA(isA<ApiException>()),
      );
      expect(h.credentials.value, credential);
      final prefs = await SharedPreferences.getInstance();
      final key = prefs.getKeys().singleWhere(
        (k) => k.startsWith('eunora.intervention-action.'),
      );
      expect(jsonDecode(prefs.getString(key)!)['body']['action'], 'accepted');
      expect(h.api.sessions.canStartNew, isTrue);
    },
  );

  test(
    'all six remote states remain distinct and unknown states fail closed',
    () async {
      final h = await setup();
      for (final state in [
        'pending',
        'accepted',
        'postponed',
        'dismissed',
        'rejected',
        'intentional_use',
      ]) {
        h.server.rows[interventionId]!['status'] = state;
        expect((await h.actions.list()).single.status, h.actions.status(state));
      }
      h.server.rows[interventionId]!['status'] = 'completed';
      await expectLater(h.actions.list(), throwsFormatException);
    },
  );

  for (final action in ApiInterventions.actions.keys) {
    test(
      'real wire action ${action.name} persists UUID before POST and restores history',
      () async {
        final h = await setup();
        h.server.beforeWrite = () async {
          final prefs = await SharedPreferences.getInstance();
          final key = prefs.getKeys().singleWhere(
            (k) => k.startsWith('eunora.intervention-action.'),
          );
          final journal = jsonDecode(prefs.getString(key)!) as Json;
          expect((journal['body'] as Json)['client_response_id'], isNotEmpty);
        };
        final item = (await h.actions.list()).single;
        await h.actions.respond(
          item.copyWith(
            status: action,
            postponedUntil: action == EunoraInterventionStatus.postponed
                ? h.server.time.add(const Duration(minutes: 10))
                : null,
          ),
        );
        expect(await h.actions.pending(interventionId), isFalse);
        final restored = await ApiInterventions(h.api).detail(interventionId);
        expect(restored.status, action);
        expect(restored.history.single.action, action);
        expect(restored.strategyName, 'rules');
        expect(restored.strategyVersion, 'rules-v1');
        expect(restored.usedInformation, isEmpty);
        expect(h.server.events, hasLength(1));
        expect(
          jsonDecode(h.server.responseBodies.single).keys
              .toSet()
              .difference({'client_response_id', 'action', 'postponed_until'}),
          isEmpty,
        );
      },
    );
  }

  test('lost response and restart retry the exact UUID and body without duplicates', () async {
    final h = await setup();
    h.server.loseResponse = true;
    final item = (await h.actions.list()).single.copyWith(
      status: EunoraInterventionStatus.accepted,
    );
    await expectLater(h.actions.respond(item), throwsA(isA<ApiException>()));
    expect(await h.actions.pending(interventionId), isTrue);
    final restarted = ApiInterventions(h.api, now: () => h.server.time);
    await restarted.retry(interventionId);
    expect(h.server.responseBodies[0], h.server.responseBodies[1]);
    expect(h.server.events, hasLength(1));
    expect(await restarted.pending(interventionId), isFalse);
  });

  test('old postponed acknowledgement is recognized even after a later remote action', () async {
    final h = await setup();
    h.server.loseResponse = true;
    final item = (await h.actions.list()).single;
    await expectLater(
      h.actions.respond(
        item.copyWith(
          status: EunoraInterventionStatus.postponed,
          postponedUntil: h.server.time.add(const Duration(minutes: 1)),
        ),
      ),
      throwsA(isA<ApiException>()),
    );
    h.server.rows[interventionId]!['status'] = 'intentional_use';
    h.server.time = h.server.time.add(const Duration(minutes: 2));
    await h.actions.retry(interventionId);
    expect(await h.actions.pending(interventionId), isFalse);
    expect(
      (await h.actions.detail(interventionId)).status,
      EunoraInterventionStatus.intentionalUse,
    );
    expect(h.server.events, hasLength(1));
  });

  test(
    'successive due postponements use fresh UUIDs while preserving their dates',
    () async {
      final h = await setup();
      for (var i = 0; i < 2; i++) {
        final item = (await h.actions.list()).single;
        await h.actions.respond(
          item.copyWith(
            status: EunoraInterventionStatus.postponed,
            postponedUntil: h.server.time.add(const Duration(minutes: 1)),
          ),
        );
        h.server.time = h.server.time.add(const Duration(minutes: 2));
      }
      expect(h.server.events, hasLength(2));
      expect(
        h.server.events.map((e) => e['client_response_id']).toSet(),
        hasLength(2),
      );
    },
  );

  test('finalized and not-yet-due interventions cannot be answered', () async {
    final h = await setup();
    for (final state in [
      'accepted',
      'dismissed',
      'rejected',
      'intentional_use',
      'postponed',
    ]) {
      h.server.rows[interventionId]!['status'] = state;
      h.server.rows[interventionId]!['postponed_until'] = h.server.time
          .add(const Duration(hours: 1))
          .toIso8601String();
      final item = (await h.actions.list()).single;
      await expectLater(
        h.actions.respond(
          item.copyWith(status: EunoraInterventionStatus.accepted),
        ),
        throwsA(isA<ApiException>()),
      );
    }
    expect(h.server.responseBodies, isEmpty);
  });

  test(
    'conflict retains action and forbids replacing it with another choice',
    () async {
      final h = await setup();
      h.server.failure = 409;
      final item = (await h.actions.list()).single;
      await expectLater(
        h.actions.respond(
          item.copyWith(status: EunoraInterventionStatus.accepted),
        ),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        h.actions.respond(
          item.copyWith(status: EunoraInterventionStatus.rejected),
        ),
        throwsA(isA<ApiException>()),
      );
      expect(h.server.responseBodies, hasLength(1));
      expect(await h.actions.pending(interventionId), isTrue);
      h.server.failure = null;
      await h.actions.retry(interventionId);
      expect(h.server.responseBodies[0], h.server.responseBodies[1]);
    },
  );

  test(
    '429 persists Retry-After across restart and does not recreate payload',
    () async {
      final h = await setup();
      h.server.failure = 429;
      h.server.retryAfter = '120';
      final item = (await h.actions.list()).single;
      await expectLater(
        h.actions.respond(
          item.copyWith(status: EunoraInterventionStatus.accepted),
        ),
        throwsA(isA<ApiException>()),
      );
      final restored = ApiInterventions(h.api, now: () => h.server.time);
      await expectLater(
        restored.retry(interventionId),
        throwsA(isA<ApiException>()),
      );
      expect(h.server.responseBodies, hasLength(1));
      h.server.time = h.server.time.add(const Duration(seconds: 121));
      h.server.failure = null;
      await restored.retry(interventionId);
      expect(h.server.responseBodies[0], h.server.responseBodies[1]);
    },
  );

  test(
    'feedback lost acknowledgement retries the same PUT and reopens remotely',
    () async {
      final h = await setup();
      h.server.loseFeedback = true;
      await expectLater(
        h.actions.feedback(interventionId, 'incorrect', true),
        throwsA(isA<ApiException>()),
      );
      await ApiInterventions(h.api).retry(interventionId);
      expect(h.server.feedbackBodies[0], h.server.feedbackBodies[1]);
      final reopened = await h.actions.detail(interventionId);
      expect(reopened.feedbackRating, 'incorrect');
      expect(reopened.falsePositive, isTrue);
      expect(reopened.status, EunoraInterventionStatus.pending);
      expect(h.server.events, isEmpty);
    },
  );

  test(
    'profile changes during preflight never send original owner response',
    () async {
      final h = await setup();
      final item = (await h.actions.list()).single;
      h.server.readGate = Completer<void>();
      final future = h.actions.respond(
        item.copyWith(status: EunoraInterventionStatus.accepted),
      );
      final expectation = expectLater(
        future,
        throwsA(isA<SessionRecoveryException>()),
      );
      await Future<void>.delayed(Duration.zero);
      final journal = jsonDecode(h.credentials.value!) as Json;
      journal['profile_id'] = 'other';
      h.credentials.value = jsonEncode(journal);
      h.server.readGate!.complete();
      await expectation;
      expect(h.server.responseBodies, isEmpty);
    },
  );

  test('corrupt pending action cannot be overwritten or posted', () async {
    final h = await setup();
    final prefs = await SharedPreferences.getInstance();
    const key =
        'eunora.intervention-action.http://interventions/api/v1.profile.$interventionId';
    await prefs.setString(key, '{broken');
    await expectLater(h.actions.retry(interventionId), throwsFormatException);
    expect(prefs.getString(key), '{broken');
    expect(h.server.responseBodies, isEmpty);
  });

  test('concurrent taps create a single terminal response', () async {
    final h = await setup();
    final item = (await h.actions.list()).single;
    await Future.wait([
      h.actions.respond(
        item.copyWith(status: EunoraInterventionStatus.accepted),
      ),
      expectLater(
        h.actions.respond(
          item.copyWith(status: EunoraInterventionStatus.rejected),
        ),
        throwsA(isA<ApiException>()),
      ),
    ]);
    expect(h.server.events, hasLength(1));
  });
}
