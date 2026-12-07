import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_pause_executions.dart';
import 'package:eunora/features/pause/data/pause_catalog_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

class PauseServer {
  final rows = <String, Json>{};
  final requests = <http.Request>[];
  bool loseStart = false, loseFinish = false, badAck = false;
  int? failure;
  String profile = 'profile';
  DateTime time = DateTime.utc(2026, 11, 10, 12);
  http.Response json(Object? value, [int status = 200]) => http.Response(
    jsonEncode(value),
    status,
    headers: {'content-type': 'application/json', 'retry-after': '30'},
  );
  Future<http.Response> send(http.Request request) async {
    requests.add(request);
    final path = request.url.path.replaceFirst('/api/v1/', '');
    if (path == 'sessions/anonymous') return json({'profile_id': profile}, 201);
    if (path == 'sessions/me') return json({'id': profile});
    if (path == 'exercises') {
      return json([
        for (final spec in pauseSpecs)
          {'id': spec.kind.name, 'duration_seconds': spec.durationSeconds},
      ]);
    }
    if (path == 'exercise-executions') {
      final offset = int.parse(request.url.queryParameters['offset'] ?? '0');
      final limit = int.parse(request.url.queryParameters['limit'] ?? '50');
      return json(rows.values.skip(offset).take(limit).toList());
    }
    final id = path.split('/')[1];
    if (request.method == 'GET') {
      return json(rows[id] ?? {}, rows.containsKey(id) ? 200 : 404);
    }
    if (failure != null) {
      return json({
        'error': {'message': 'test failure'},
      }, failure!);
    }
    final body = jsonDecode(request.body) as Json;
    if (request.method == 'PUT') {
      rows.putIfAbsent(
        id,
        () => {
          'id': id,
          ...body,
          'status': 'active',
          'client_finish_id': null,
          'ended_at': null,
          'effective_seconds': null,
          'result': null,
        },
      );
      if (loseStart) {
        loseStart = false;
        throw http.ClientException('lost start');
      }
      return json(rows[id], 201);
    }
    rows[id]!.addAll(body);
    if (loseFinish) {
      loseFinish = false;
      throw http.ClientException('lost finish');
    }
    return json({...rows[id]!, if (badAck) 'effective_seconds': 999});
  }
}

class PauseHarness {
  final server = PauseServer();
  late final ApiClient api;
  late ApiPauseExecutions pauses;
  PauseHarness() {
    final transport = ApiTransport(
      baseUrl: 'http://localhost/api/v1',
      client: MockClient(server.send),
    );
    api = ApiClient(
      transport,
      AnonymousSessions(transport, MemoryCredentials()),
    );
    pauses = ApiPauseExecutions(api, now: () => server.time);
  }
  Future<void> connect() => api.sessions.connect();
  void restartRecorder() =>
      pauses = ApiPauseExecutions(api, now: () => server.time);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<PauseHarness> setup() async {
    final h = PauseHarness();
    await h.connect();
    return h;
  }

  test('ANA05 reads every page of confirmed pause history', () async {
    final h = await setup();
    for (var i = 0; i < 205; i++) {
      h.server.rows['pause-$i'] = {'id': 'pause-$i'};
    }
    final rows = await h.pauses.fullHistory();
    expect(rows, hasLength(205));
    expect(rows.map((row) => row['id']).toSet(), hasLength(205));
    expect(
      h.server.requests
          .where((r) => r.url.path.endsWith('/exercise-executions'))
          .map((r) => r.url.queryParameters['offset']),
      ['0', '100', '200'],
    );
  });

  test(
    'lost start is recovered with its exact UUID and body after restart',
    () async {
      final h = await setup();
      h.server.loseStart = true;
      await expectLater(
        h.pauses.start('breathing'),
        throwsA(isA<ApiException>()),
      );
      final pending = await h.pauses.pending();
      h.restartRecorder();
      final row = await h.pauses.retry();
      expect(row!['id'], pending!['id']);
      expect(row['status'], 'active');
      final puts = h.server.requests.where((r) => r.method == 'PUT').toList();
      expect(puts[0].url, puts[1].url);
      expect(puts[0].body, puts[1].body);
      expect(h.server.rows.length, 1);
      await expectLater(h.pauses.start('walk'), throwsA(isA<ApiException>()));
    },
  );

  test(
    'lost finish replays the exact frozen terminal operation only once',
    () async {
      final h = await setup();
      await h.pauses.start(
        'walk',
        interventionId: 'owned-intervention',
        focusSessionId: 'owned-focus',
      );
      h.server.time = h.server.time.add(const Duration(seconds: 20));
      h.server.loseFinish = true;
      await expectLater(
        h.pauses.finish(completed: true, effectiveSeconds: 15),
        throwsA(isA<ApiException>()),
      );
      final pending = await h.pauses.pending();
      h.restartRecorder();
      h.server.time = h.server.time.add(const Duration(minutes: 5));
      // A later back/abandon action must not replace an already submitted completion.
      final row = await h.pauses.finish(completed: false, effectiveSeconds: 0);
      final patches = h.server.requests
          .where((r) => r.method == 'PATCH')
          .toList();
      expect(patches[0].body, patches[1].body);
      expect(row['status'], 'completed');
      expect(row['effective_seconds'], 15);
      expect(
        row['client_finish_id'],
        (pending!['finish'] as Json)['client_finish_id'],
      );
      expect(await h.pauses.pending(), isNull);
      expect(
        (await h.pauses.history())
            .where((r) => r['status'] == 'completed')
            .length,
        1,
      );
      expect(row['intervention_id'], 'owned-intervention');
      expect(row['focus_session_id'], 'owned-focus');
    },
  );

  for (final status in [401, 409, 422, 429, 500]) {
    test(
      'HTTP $status preserves pending finish and its original identity',
      () async {
        final h = await setup();
        await h.pauses.start('sensory');
        h.server.failure = status;
        await expectLater(
          h.pauses.finish(completed: true, effectiveSeconds: 0),
          throwsA(isA<ApiException>()),
        );
        if (status == 401) {
          final prefs = await SharedPreferences.getInstance();
          expect(
            prefs.getKeys().where(
              (k) => k.startsWith('eunora.pause-execution.'),
            ),
            isNotEmpty,
          );
          h.server.failure = null;
          await h.api.sessions.connect();
        }
        final before = await h.pauses.pending();
        expect(before!['finish'], isNotNull);
        h.server.failure = null;
        if (status == 429) {
          final count = h.server.requests.length;
          await expectLater(h.pauses.retry(), throwsA(isA<ApiException>()));
          expect(h.server.requests.length, count);
          h.server.time = h.server.time.add(const Duration(seconds: 31));
        }
        await h.pauses.retry();
        expect(await h.pauses.pending(), isNull);
        expect(
          h.server.rows.values.single['client_finish_id'],
          (before['finish'] as Json)['client_finish_id'],
        );
      },
    );
  }

  test('bad acknowledgement cannot clear the pending completion', () async {
    final h = await setup();
    await h.pauses.start('meditation');
    h.server.badAck = true;
    await expectLater(
      h.pauses.finish(completed: true, effectiveSeconds: 0),
      throwsFormatException,
    );
    expect(await h.pauses.pending(), isNotNull);
    h.server.badAck = false;
    await h.pauses.retry();
    expect(await h.pauses.pending(), isNull);
  });

  test(
    'rejected start is discarded explicitly only after server absence',
    () async {
      final h = await setup();
      h.server.failure = 422;
      await expectLater(h.pauses.start('walk'), throwsA(isA<ApiException>()));
      expect(await h.pauses.pending(), isNotNull);
      await h.pauses.discardRejectedStart();
      expect(await h.pauses.pending(), isNull);
      h.server.failure = null;
      await h.pauses.start('walk');
    },
  );

  test('ambiguous start cannot be discarded and private drafts never enter requests', () async {
    final h = await setup();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(await h.pauses.privateDraftKey(), 'MY PRIVATE NOTE');
    h.server.loseStart = true;
    await expectLater(
      h.pauses.start('mentalDump'),
      throwsA(isA<ApiException>()),
    );
    await expectLater(
      h.pauses.discardRejectedStart(),
      throwsA(isA<ApiException>()),
    );
    await h.pauses.retry();
    await h.pauses.finish(completed: false, effectiveSeconds: 0);
    expect(
      h.server.requests.map((r) => r.body).join(),
      isNot(contains('MY PRIVATE NOTE')),
    );
    expect(
      prefs.getString(await h.pauses.privateDraftKey()),
      'MY PRIVATE NOTE',
    );
  });

  test(
    'profile change preserves the old journal and scopes private drafts',
    () async {
      final h = await setup();
      await h.pauses.start('breathing');
      final oldKey = await h.pauses.privateDraftKey();
      await h.api.sessions.forgetDeletedProfile();
      h.server.profile = 'other-profile';
      await h.api.sessions.connect();
      expect(await h.pauses.pending(), isNull);
      expect(await h.pauses.privateDraftKey(), isNot(oldKey));
      expect(
        (await SharedPreferences.getInstance()).getKeys().where(
          (k) => k.endsWith('.profile'),
        ),
        isNotEmpty,
      );
      expect(h.server.rows.length, 1);
    },
  );

  test(
    'history uses bounded explicit pagination and catalog matches ten kinds',
    () async {
      final h = await setup();
      expect((await h.pauses.catalog()).length, 10);
      await h.pauses.history(offset: 20, limit: 20);
      expect(h.server.requests.last.url.queryParameters, {
        'limit': '20',
        'offset': '20',
      });
    },
  );

  test(
    'an existing server execution prevents discarding a rejected start',
    () async {
      final h = await setup();
      h.server.failure = 422;
      await expectLater(h.pauses.start('walk'), throwsA(isA<ApiException>()));
      final journal = (await h.pauses.pending())!;
      h.server.rows[journal['id'] as String] = {
        'id': journal['id'],
        'status': 'active',
      };
      await expectLater(
        h.pauses.discardRejectedStart(),
        throwsA(isA<ApiException>()),
      );
      expect(await h.pauses.pending(), isNotNull);
    },
  );

  test(
    'unexpected private fields in a stored operation never reach transport',
    () async {
      final h = await setup();
      await h.pauses.start('walk');
      final prefs = await SharedPreferences.getInstance();
      final key = prefs.getKeys().singleWhere(
        (key) => key.startsWith('eunora.pause-execution.'),
      );
      final journal = jsonDecode(prefs.getString(key)!) as Json;
      (journal['start'] as Json)['private_note'] = 'PRIVATE CONTENT';
      await prefs.setString(key, jsonEncode(journal));
      final count = h.server.requests.length;
      await expectLater(h.pauses.retry(), throwsFormatException);
      expect(h.server.requests.length, count);
      expect(prefs.getString(key), contains('PRIVATE CONTENT'));
    },
  );
}
