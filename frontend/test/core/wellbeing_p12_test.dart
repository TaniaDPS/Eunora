import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/features/wellbeing/data/mood_energy_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

class WellbeingServer {
  final requests = <http.Request>[];
  final allRequests = <http.Request>[];
  final rows = <String, Json>{};
  bool active = false, losePut = false, offline = false, loseDelete = false;
  bool badAck = false;
  int? failure;
  String profile = 'profile-a';
  String grant = '2026-11-10T12:00:00Z';
  bool current = true;
  String noticeVersion = 'wellbeing-v2';
  void Function()? beforePut;
  int noticeReads = 0;
  int? failNoticeAtRead;
  Iterable<http.Request> get consentWrites => allRequests.where(
    (r) => r.method == 'POST' && r.url.path.endsWith('/privacy/consent-events'),
  );
  http.Response json(Object? data, [int status = 200]) => http.Response(
    jsonEncode(data),
    status,
    headers: {'content-type': 'application/json'},
  );

  Future<http.Response> send(http.Request request) async {
    requests.add(request);
    allRequests.add(request);
    if (offline) throw http.ClientException('offline');
    final path = request.url.path.replaceFirst('/api/v1/', '');
    if (path == 'sessions/anonymous') return json({'profile_id': profile}, 201);
    if (path == 'sessions/me') return json({'id': profile});
    if (path == 'privacy/consents') {
      noticeReads++;
      if (noticeReads == failNoticeAtRead) {
        throw http.ClientException('notice response lost');
      }
      return json([
        {
          'consent_type': 'wellbeing_history',
          'is_active': active,
          'is_current': current,
          'last_action': active ? 'granted' : null,
          'required_notice_version': noticeVersion,
          'notice_version': active ? noticeVersion : null,
          'occurred_at': active ? grant : null,
        },
      ]);
    }
    if (path == 'privacy/consent-events') {
      final body = jsonDecode(request.body) as Json;
      active = body['action'] == 'granted';
      current = true;
      return json({...body, 'occurred_at': grant}, 201);
    }
    if (path == 'wellbeing-check-ins') {
      final offset = int.parse(request.url.queryParameters['offset'] ?? '0');
      return json(rows.values.skip(offset).take(100).toList());
    }
    if (failure != null) return json({}, failure!);
    final id = path.split('/').last;
    if (request.method == 'DELETE') {
      rows.remove(id);
      if (loseDelete) {
        loseDelete = false;
        throw http.ClientException('lost delete');
      }
      return http.Response('', 204);
    }
    final body = jsonDecode(request.body) as Json;
    beforePut?.call();
    if (!active ||
        !current ||
        body['consent_event_at'] != grant ||
        body['consent_notice_version'] != noticeVersion ||
        DateTime.parse(grant)
            .isAfter(DateTime.parse(body['recorded_at'] as String))) {
      return json({
        'error': {'code': 'wellbeing_consent_required'},
      }, 403);
    }
    body.remove('consent_event_at');
    body.remove('consent_notice_version');
    rows.putIfAbsent(id, () => {'id': id, ...body});
    if (losePut) {
      losePut = false;
      throw http.ClientException('lost put');
    }
    return json({...rows[id]!, if (badAck) 'mood': 1}, 201);
  }
}

class Harness {
  final server = WellbeingServer();
  late final ApiClient api;
  late MoodEnergyStore store;
  Harness({
    String baseUrl = 'http://localhost/api/v1',
    String profile = 'profile-a',
  }) {
    server.profile = profile;
    final transport = ApiTransport(
      baseUrl: baseUrl,
      client: MockClient(server.send),
    );
    api = ApiClient(
      transport,
      AnonymousSessions(transport, MemoryCredentials()),
    );
    restart();
  }
  void restart() => store = MoodEnergyStore(api: api);
  Future<void> share() {
    // Simulate an authorization previously granted from Privacy/onboarding.
    server.active = true;
    return store.save(mood: 4, energy: 2, note: 'NOTA PRIVADA');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<Harness> setup() async {
    final h = Harness();
    await h.api.sessions.connect();
    addTearDown(
      () => expect(
        h.server.allRequests.any(
          (r) =>
              r.body.contains('NOTA PRIVADA') ||
              r.url.toString().contains('NOTA PRIVADA'),
        ),
        false,
      ),
    );
    return h;
  }

  test('existing consent survives notice failure and restart', () async {
    final h = await setup();
    h.server.failNoticeAtRead = 2;
    await h.share();
    expect(h.server.requests.where((r) => r.method == 'PUT'), isEmpty);
    h.restart();
    await h.store.load();
    final pending = h.store.latest!;
    expect(pending.pending, true);
    expect(pending.consentEventAt, h.server.grant);
    expect(pending.consentNoticeVersion, 'wellbeing-v2');
    await h.store.retrySync();
    expect(h.store.latest!.synced, true);
    expect(h.store.latest!.id, pending.id);
    expect(h.store.latest!.note, 'NOTA PRIVADA');
    expect(h.server.consentWrites, isEmpty);
    expect(h.server.rows.length, 1);
  });

  for (final active in [false, true]) {
    test('save respects existing consent (active=$active)', () async {
      final h = await setup();
      h.server.active = active;
      await h.store.save(mood: 4, energy: 2, note: 'NOTA PRIVADA');
      h.restart();
      await h.store.load();
      expect(h.store.latest!.note, 'NOTA PRIVADA');
      expect(h.store.latest!.synced, active);
      expect(h.server.rows.length, active ? 1 : 0);
      expect(h.server.consentWrites, isEmpty);
    });
  }

  test('grant after capture leaves record local permanently', () async {
    final h = await setup();
    h.server.active = true;
    final at = DateTime.parse(h.server.grant)
        .subtract(const Duration(seconds: 1));
    await h.store.save(
      mood: 4,
      energy: 2,
      note: 'NOTA PRIVADA',
      recordedAt: at,
    );
    expect(h.store.latest!.pending, false);
    await h.store.retrySync();
    expect(h.server.rows, isEmpty);
    expect(h.store.latest!.note, 'NOTA PRIVADA');
  });

  for (final regrant in [false, true]) {
    test(
      'server rejects consent changed between GET and PUT (regrant=$regrant)',
      () async {
        final h = await setup();
        h.server.beforePut = () {
          h.server.active = regrant;
          h.server.grant = '2026-11-10T13:00:00Z';
        };
        await h.share();
        expect(h.server.rows, isEmpty);
        expect(h.store.latest!.pending, false);
        expect(h.store.latest!.synced, false);
        expect(h.store.latest!.note, 'NOTA PRIVADA');
        h.server.beforePut = null;
        h.server.active = true;
        await h.store.retrySync();
        expect(h.server.rows, isEmpty);
      },
    );
  }

  test('pending offline revocation blocks upload after reconnect', () async {
    final h = await setup();
    h.server.failNoticeAtRead = 2;
    await h.share();
    final queue = DurableOperations(h.api);
    final settings = ApiSettings(h.api);
    addTearDown(queue.dispose);
    h.server.offline = true;
    await expectLater(
      settings.setConsent(
        'wellbeing_history',
        false,
        noticeVersion: 'wellbeing-v2',
      ),
      throwsA(isA<ApiException>()),
    );
    h.server.offline = false;
    await h.store.retrySync();
    expect(h.server.rows, isEmpty);
    expect(h.store.latest!.pending, false);
    expect(h.store.latest!.note, 'NOTA PRIVADA');
  });

  test('legacy notice cannot authorize automatic sharing', () async {
    final h = await setup();
    h.server.active = true;
    h.server.noticeVersion = 'wellbeing-v1';
    await h.store.save(mood: 4, energy: 2, note: 'NOTA PRIVADA');
    expect(h.store.latest!.pending, false);
    expect(h.server.rows, isEmpty);
    expect(h.server.consentWrites, isEmpty);
  });

  test('expired consent is never renewed by saving a record', () async {
    final h = await setup();
    h.server.active = true;
    h.server.current = false;
    await h.store.save(mood: 4, energy: 2, note: 'NOTA PRIVADA');
    expect(h.store.latest!.pending, false);
    expect(h.server.rows, isEmpty);
    expect(h.server.consentWrites, isEmpty);
  });

  test(
    'revocation after a notice failure cancels the durable authorization',
    () async {
      final h = await setup();
      h.server.failNoticeAtRead = 2;
      await h.share();
      h.server.active = false;
      h.restart();
      await h.store.retrySync();
      expect(h.store.latest!.pending, false);
      h.server.active = true;
      h.server.grant = '2026-11-10T13:00:00Z';
      await h.store.retrySync();
      expect(h.server.consentWrites, isEmpty);
      expect(h.server.requests.where((r) => r.method == 'PUT'), isEmpty);
    },
  );

  test('an updated notice never reauthorizes an older queued record', () async {
    final h = await setup();
    h.server.losePut = true;
    await h.share();
    h.server.noticeVersion = 'wellbeing-v3';
    // Even an unchanged timestamp cannot bind a queued v2 record to v3.
    h.restart();
    await h.store.retrySync();
    expect(h.store.latest!.pending, false);
    expect(h.server.requests.where((r) => r.method == 'PUT').length, 1);
    expect(h.server.consentWrites, isEmpty);
  });

  test('explicit renewal authorizes only the newly selected record', () async {
    final h = await setup();
    h.server.losePut = true;
    await h.share();
    h.server.grant = '2026-11-10T13:00:00Z';
    // Simulate explicit renewal from Privacy, not from save().
    h.server.current = true;
    await h.store.save(mood: 5, energy: 5, note: 'NOTA PRIVADA');
    expect(h.store.entries.first.pending, false);
    expect(h.store.entries.first.synced, false);
    expect(h.store.latest!.synced, true);
    expect(h.server.requests.where((r) => r.method == 'PUT').length, 2);
    expect(h.server.consentWrites, isEmpty);
  });

  test(
    'a legacy queue without a notice binding cannot acquire one on retry',
    () async {
      final h = await setup();
      h.server.losePut = true;
      await h.share();
      final prefs = await SharedPreferences.getInstance();
      const key = 'eunora.wellbeing.http://localhost/api/v1.profile-a';
      final saved = jsonDecode(prefs.getString(key)!) as Json;
      (saved['entries'] as List).cast<Json>().single.remove(
        'consent_notice_version',
      );
      await prefs.setString(key, jsonEncode(saved));
      h.restart();
      await h.store.retrySync();
      expect(h.store.latest!.pending, false);
      expect(h.store.latest!.note, 'NOTA PRIVADA');
      expect(h.server.requests.where((r) => r.method == 'PUT').length, 1);
      expect(h.server.consentWrites, isEmpty);
    },
  );

  test(
    'a stale notice blocks retries without granting automatically',
    () async {
      final h = await setup();
      h.server.losePut = true;
      await h.share();
      h.server.current = false;
      h.restart();
      await h.store.retrySync();
      expect(h.store.latest!.pending, false);
      expect(h.server.requests.where((r) => r.method == 'PUT').length, 1);
      expect(h.server.consentWrites, isEmpty);
    },
  );

  test(
    'records and authorizations remain partitioned by server and profile',
    () async {
      final h = await setup();
      h.server.failNoticeAtRead = 2;
      await h.share();
      for (final other in [
        Harness(profile: 'profile-b'),
        Harness(baseUrl: 'http://other/api/v1'),
      ]) {
        await other.api.sessions.connect();
        await other.store.retrySync();
        expect(other.store.entries, isEmpty);
        expect(other.server.requests.any((r) => r.method == 'PUT'), false);
      }
      h.restart();
      await h.store.retrySync();
      expect(h.store.latest!.synced, true);
    },
  );

  test(
    'unavailable consent leaves the record local even after reconnecting',
    () async {
      final h = await setup();
      h.server.requests.clear();
      h.server.offline = true;
      await h.store.save(mood: 5, energy: 3, note: 'privada');
      h.restart();
      await h.store.load();
      expect(h.store.latest!.mood, 5);
      expect(h.store.latest!.note, 'privada');
      expect(h.store.latest!.pending, false);
      expect(h.server.requests.where((r) => r.method == 'PUT'), isEmpty);
      h.server.offline = false;
      h.server.active = true;
      await h.store.retrySync();
      expect(h.server.rows, isEmpty);
      expect(h.server.consentWrites, isEmpty);
    },
  );

  test(
    'lost upload replays exact UUID/payload after restart; note never leaves',
    () async {
      final h = await setup();
      h.server.losePut = true;
      await h.share();
      expect(h.store.latest!.pending, true);
      h.restart();
      await h.store.retrySync();
      expect(h.store.latest!.synced, true);
      final puts = h.server.requests.where((r) => r.method == 'PUT').toList();
      expect(puts.length, 2);
      expect(puts[0].url, puts[1].url);
      expect(puts[0].body, puts[1].body);
      expect(h.server.rows.length, 1);
      expect((jsonDecode(puts[0].body) as Json).keys.toSet(), {
        'recorded_at',
        'time_zone',
        'mood',
        'energy',
        'consent_event_at',
        'consent_notice_version',
      });
      expect(
        h.server.requests.any((r) => r.body.contains('NOTA PRIVADA')),
        false,
      );
      expect(h.store.latest!.note, 'NOTA PRIVADA');
    },
  );

  test(
    'revocation cancels pending values without regrant or later silent upload',
    () async {
      final h = await setup();
      h.server.losePut = true;
      await h.share();
      h.server.active = false;
      h.server.requests.clear();
      h.restart();
      await h.store.retrySync();
      expect(h.store.latest!.pending, false);
      expect(
        h.server.requests.any((r) => r.method == 'PUT' || r.method == 'POST'),
        false,
      );
      h.server.active = true;
      await h.store.retrySync();
      expect(h.server.requests.any((r) => r.method == 'PUT'), false);
    },
  );

  test(
    'new grant shares only selected record, never historical local entries',
    () async {
      final h = await setup();
      await h.store.save(mood: 1, energy: 1);
      await h.share();
      expect(h.server.rows.length, 1);
      expect(h.store.entries.first.synced, false);
    },
  );

  for (final status in [401, 403, 409, 422, 429, 503]) {
    test(
      'HTTP $status preserves local data and never marks an upload confirmed',
      () async {
        final h = await setup();
        h.server.failure = status;
        await h.share();
        expect(h.store.latest!.synced, false);
        expect(h.store.latest!.note, 'NOTA PRIVADA');
        expect(h.store.latest!.pending, true);
      },
    );
  }

  test('bad acknowledgement remains pending', () async {
    final h = await setup();
    h.server.badAck = true;
    await h.share();
    expect(h.store.latest!.pending, true);
    h.server.badAck = false;
    await h.store.retrySync();
    expect(h.store.latest!.synced, true);
  });

  test('a new grant cannot revive an old pending upload', () async {
    final h = await setup();
    h.server.losePut = true;
    await h.share();
    h.server.requests.clear();
    h.server.grant = '2026-11-10T13:00:00Z';
    h.restart();
    await h.store.retrySync();
    expect(h.store.latest!.pending, false);
    expect(h.server.requests.any((r) => r.method == 'PUT'), false);
    // The lost response may have left a row remotely. Deletion must still cover it.
    final id = h.store.latest!.id!;
    await h.store.remove(id);
    expect(h.server.rows, isEmpty);
  });

  test(
    'lost delete persists tombstone and cannot restore row on history refresh',
    () async {
      final h = await setup();
      await h.share();
      final id = h.store.latest!.id!;
      h.server.loseDelete = true;
      await h.store.remove(id);
      h.restart();
      await h.store.load();
      expect(h.store.entries, isEmpty);
      await h.store.retrySync();
      expect(h.server.rows, isEmpty);
      expect(h.server.requests.where((r) => r.method == 'DELETE').length, 2);
    },
  );

  test(
    'local export excludes notes by default and includes them only on request',
    () async {
      final store = MoodEnergyStore(persistenceKey: 'local');
      await store.save(mood: 3, energy: 3, note: 'privada');
      expect(await store.exportJson(), isNot(contains('privada')));
      expect(await store.exportJson(includeNotes: true), contains('privada'));
      final restarted = MoodEnergyStore(persistenceKey: 'local');
      await restarted.load();
      expect(restarted.latest!.note, 'privada');
      await restarted.remove(restarted.latest!.id!);
      await store.load();
      expect(store.entries, isEmpty);
    },
  );

  test(
    'history paginates and merges by UUID preserving own private note',
    () async {
      final h = await setup();
      await h.share();
      for (var i = 0; i < 101; i++) {
        h.server.rows['remote-$i'] = {
          'id': 'remote-$i',
          'recorded_at': DateTime.now().toUtc().toIso8601String(),
          'time_zone': 'UTC',
          'mood': 2,
          'energy': 3,
        };
      }
      await h.store.refreshHistory();
      expect(h.store.entries.length, 102);
      await h.store.refreshHistory();
      expect(h.store.entries.length, 102);
      expect(
        h.store.entries.where((e) => e.note != null).single.note,
        'NOTA PRIVADA',
      );
    },
  );
}
