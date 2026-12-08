import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class MemoryCredentials implements CredentialStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
  @override
  Future<void> delete() async => value = null;
}

void main() {
  test('requested intervention preserves backend error codes only for its endpoint', () async {
    final transport = ApiTransport(
      baseUrl: 'http://api/api/v1',
      client: MockClient(
        (_) async => http.Response(
          '{"error":{"code":"no_available_usage_metric"}}',
          409,
        ),
      ),
    );
    await expectLater(
      transport.send('POST', 'interventions/requested'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.status, 'status', 409)
            .having((error) => error.code, 'code', 'no_available_usage_metric'),
      ),
    );
    await expectLater(
      transport.send('POST', 'usage-metrics'),
      throwsA(
        isA<ApiException>().having((error) => error.code, 'code', isNull),
      ),
    );
  });

  test('profile-scoped writes verify authenticated owner before transport sends a body', () async {
    final transport = ApiTransport(
      baseUrl: 'http://api/api/v1',
      client: MockClient((request) async {
        expect(request.url.path, endsWith('/sessions/anonymous'));
        return http.Response('{"profile_id":"new-owner"}', 201);
      }),
    );
    final api = ApiClient(
      transport,
      AnonymousSessions(transport, MemoryCredentials()),
    );
    await expectLater(
      api.request(
        'POST',
        'usage-metrics',
        expectedProfileId: 'original-owner',
        body: {'private': 'aggregate'},
      ),
      throwsA(isA<SessionRecoveryException>()),
    );
    expect(api.sessions.profileId, 'new-owner');
    expect(api.sessions.canStartNew, isFalse);
  });
  for (final value in ['120', 'Sun, 08 Nov 2099 12:00:00 GMT', 'invalid']) {
    test('Retry-After supports seconds and HTTP dates: $value', () async {
      final transport = ApiTransport(
        baseUrl: 'http://api/api/v1',
        client: MockClient(
          (_) async =>
              http.Response('{}', 429, headers: {'retry-after': value}),
        ),
      );
      try {
        await transport.send('POST', 'usage-metrics');
        fail('Expected rate limit');
      } on ApiException catch (failure) {
        expect(failure.status, 429);
        if (value == '120') {
          expect(failure.retryAfter, const Duration(seconds: 120));
        } else if (value == 'invalid') {
          expect(failure.retryAfter, isNull);
        } else {
          expect(failure.retryAfter!.inDays, greaterThan(365));
        }
      }
    });
  }
  test('fresh installation does not create a profile before acknowledging the notice', () async {
    final store = MemoryCredentials();
    final sessions = AnonymousSessions(
      ApiTransport(
        baseUrl: 'http://api/api/v1',
        client: MockClient((_) async {
          fail('No request may be sent before the user finishes onboarding.');
        }),
      ),
      store,
    );
    expect(await sessions.restore(), isFalse);
    expect(store.value, isNull);
  });

  test('credential is canonical, persisted before POST and shared by simultaneous callers', () async {
    final store = MemoryCredentials();
    var calls = 0;
    final transport = ApiTransport(
      baseUrl: 'http://localhost:8000/api/v1',
      client: MockClient((request) async {
        calls++;
        expect(request.method, 'POST');
        expect(request.headers.containsKey('Authorization'), isFalse);
        final body = jsonDecode(request.body) as Json;
        final token = body['client_session_token'] as String;
        expect(token, startsWith('bd_'));
        expect(
          base64Url.decode(base64Url.normalize(token.substring(3))),
          hasLength(32),
        );
        expect(jsonDecode(store.value!)['token'], token);
        expect(body['privacy_notice_acknowledged'], isTrue);
        expect(body['privacy_notice_version'], 'privacy-v1');
        return http.Response(
          jsonEncode({'profile_id': 'profile', 'session_token': token}),
          201,
        );
      }),
    );
    final sessions = AnonymousSessions(transport, store);
    final tokens = await Future.wait([sessions.connect(), sessions.connect()]);
    expect(tokens[0], tokens[1]);
    expect(calls, 1);
    expect(jsonDecode(store.value!)['profile_id'], 'profile');
  });

  test('lost creation response retries the same saved credential', () async {
    final store = MemoryCredentials();
    final tokens = <String>[];
    final sessions = AnonymousSessions(
      ApiTransport(
        baseUrl: 'http://api/api/v1',
        client: MockClient((request) async {
          tokens.add(
            (jsonDecode(request.body) as Json)['client_session_token']
                as String,
          );
          if (tokens.length == 1) throw http.ClientException('offline');
          return http.Response(jsonEncode({'profile_id': 'same-profile'}), 200);
        }),
      ),
      store,
    );
    await expectLater(sessions.connect(), throwsA(isA<ApiException>()));
    expect(
      (jsonDecode(store.value!) as Json).containsKey('profile_id'),
      isFalse,
    );
    await sessions.connect();
    expect(tokens, [tokens.first, tokens.first]);
  });

  test('restart recovers the same profile and protected calls include exactly one Bearer', () async {
    final token = newSessionToken();
    final store = MemoryCredentials()
      ..value = jsonEncode({'token': token, 'profile_id': 'saved-profile'});
    final transport = ApiTransport(
      baseUrl: 'http://api/api/v1',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer $token');
        return http.Response(
          request.url.path.endsWith('/sessions/me')
              ? '{"id":"saved-profile"}'
              : '[]',
          200,
        );
      }),
    );
    final api = ApiClient(transport, AnonymousSessions(transport, store));
    expect(await api.list('habits'), isEmpty);
    expect(api.sessions.profileId, 'saved-profile');
  });

  test('401 never erases credentials or creates another profile', () async {
    final store = MemoryCredentials()
      ..value = jsonEncode({
        'token': newSessionToken(),
        'profile_id': 'existing',
      });
    final saved = store.value;
    final sessions = AnonymousSessions(
      ApiTransport(
        baseUrl: 'http://api/api/v1',
        client: MockClient((request) async {
          expect(request.method, 'GET');
          return http.Response('{"error":{"code":"unauthorized"}}', 401);
        }),
      ),
      store,
    );
    await expectLater(
      sessions.connect(),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)),
    );
    expect(store.value, saved);
  });

  test('pagination loads all pages instead of truncating at 100', () async {
    final transport = ApiTransport(
      baseUrl: 'http://api/api/v1',
      client: MockClient((request) async {
        if (request.method == 'POST') {
          return http.Response('{"profile_id":"p"}', 201);
        }
        final offset = int.parse(request.url.queryParameters['offset']!);
        return http.Response(
          jsonEncode(
            List.generate(offset == 0 ? 100 : 1, (i) => {'id': offset + i}),
          ),
          200,
        );
      }),
    );
    final api = ApiClient(
      transport,
      AnonymousSessions(transport, MemoryCredentials()),
    );
    final rows = await api.list('goals');
    expect(rows, hasLength(101));
    expect(rows.last['id'], 100);
  });
}
