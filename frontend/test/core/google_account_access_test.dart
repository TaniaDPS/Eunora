import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'api_client_test.dart' show MemoryCredentials;

void main() {
  test(
    'Google exchanges identity and restores only the Eunora credential',
    () async {
      final credentials = MemoryCredentials();
      String? accepted;
      final transport = ApiTransport(
        baseUrl: 'http://accounts/api/v1',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/auth/google')) {
            expect(request.headers['authorization'], isNull);
            final body = jsonDecode(request.body) as Json;
            expect(body['id_token'], 'google-test-token');
            expect(body.containsKey('display_name'), isFalse);
            expect(body['privacy_notice_acknowledged'], true);
            accepted = body['client_session_token'] as String;
            return http.Response(
              jsonEncode({
                'profile_id': 'google-profile',
                'email': 'persona@example.org',
                'session_token': accepted,
                'created': true,
              }),
              200,
            );
          }
          expect(request.url.path, endsWith('/sessions/me'));
          expect(request.headers['authorization'], 'Bearer $accepted');
          return http.Response('{"id":"google-profile"}', 200);
        }),
      );
      final sessions = AnonymousSessions(transport, credentials);
      expect(
        await sessions.loginWithGoogle(
          'google-test-token',
          'persona@example.org',
          localNickname: 'No transferir',
        ),
        true,
      );
      expect(sessions.accountEmail, 'persona@example.org');
      expect(credentials.value, isNot(contains('google-test-token')));
      final restored = AnonymousSessions(transport, credentials);
      expect(await restored.restore(), true);
      expect(restored.profileId, 'google-profile');
      expect(restored.accountEmail, 'persona@example.org');
    },
  );

  test(
    'Google rejection does not discard an existing anonymous credential',
    () async {
      final credentials = MemoryCredentials();
      final transport = ApiTransport(
        baseUrl: 'http://accounts/api/v1',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/sessions/anonymous')) {
            return http.Response('{"profile_id":"anonymous"}', 201);
          }
          if (request.url.path.endsWith('/auth/google')) {
            expect(request.headers['authorization'], isNotNull);
            final body = jsonDecode(request.body) as Json;
            expect(body['display_name'], 'Apodo local');
            return http.Response('{}', 409);
          }
          if (request.url.path.endsWith('/auth/me')) {
            return http.Response('{}', 401);
          }
          return http.Response('{"id":"anonymous"}', 200);
        }),
      );
      final sessions = AnonymousSessions(transport, credentials);
      final token = await sessions.connect();
      await expectLater(
        sessions.loginWithGoogle(
          'google-test-token',
          'persona@example.org',
          linkCurrentProfile: true,
          localNickname: 'Apodo local',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(await sessions.connect(), token);
      expect(sessions.profileId, 'anonymous');
      expect(sessions.accountEmail, isNull);
      expect(credentials.value, isNot(contains('google-test-token')));
    },
  );

  for (final status in [401, 503, 200]) {
    test('switch from pending email to Google after lookup $status', () async {
      final credentials = MemoryCredentials();
      final journal = <String, dynamic>{
        'token': 'old-token',
        'profile_id': 'old-profile',
        'notice_version': 'privacy-v1',
        'account_candidate': 'pending-token',
        'account_login_email': 'old@example.org',
      };
      credentials.value = jsonEncode(journal);
      final original = credentials.value;
      var googleRequests = 0;
      final transport = ApiTransport(
        baseUrl: 'http://accounts/api/v1',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/auth/me')) {
            expect(request.headers['authorization'], 'Bearer pending-token');
            return http.Response(
              status == 200
                  ? '{"profile_id":"old-account","email":"old@example.org"}'
                  : '{}',
              status,
            );
          }
          expect(request.url.path, endsWith('/auth/google'));
          expect(request.headers['authorization'], isNull);
          googleRequests++;
          final body = jsonDecode(request.body) as Json;
          expect(body['client_session_token'], isNot('pending-token'));
          expect(body.containsKey('display_name'), isFalse);
          return http.Response(
            jsonEncode({
              'profile_id': 'new-account',
              'email': 'new@example.org',
              'created': false,
            }),
            200,
          );
        }),
      );
      final sessions = AnonymousSessions(transport, credentials);
      if (status == 401) {
        await expectLater(sessions.restore(), throwsA(isA<ApiException>()));
        expect(credentials.value, original);
        expect(
          await sessions.loginWithGoogle('google-token', 'new@example.org'),
          false,
        );
        expect(sessions.profileId, 'new-account');
        expect(googleRequests, 1);
        expect(jsonDecode(credentials.value!)['account_candidate'], isNull);
      } else {
        await expectLater(
          sessions.loginWithGoogle('google-token', 'new@example.org'),
          throwsA(isA<ApiException>()),
        );
        expect(credentials.value, original);
        expect(googleRequests, 0);
      }
    });
  }

  test('switch to email clears unconfirmed Google linking metadata', () async {
    final credentials = MemoryCredentials();
    credentials.value = jsonEncode({
      'token': 'old-token',
      'profile_id': 'old-profile',
      'notice_version': 'privacy-v1',
      'account_candidate': 'pending-token',
      'account_login_email': 'same@example.org',
      'account_login_provider': 'google',
      'account_google_link': true,
      'account_google_nickname': 'Apodo local',
    });
    final transport = ApiTransport(
      baseUrl: 'http://accounts/api/v1',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/auth/me')) {
          return http.Response('{}', 401);
        }
        expect(request.url.path, endsWith('/auth/login'));
        final body = jsonDecode(request.body) as Json;
        expect(body['client_session_token'], isNot('pending-token'));
        final pending = jsonDecode(credentials.value!) as Json;
        expect(pending['account_login_provider'], 'email');
        expect(pending.containsKey('account_google_link'), isFalse);
        expect(pending.containsKey('account_google_nickname'), isFalse);
        return http.Response(
          '{"profile_id":"registered","email":"same@example.org"}',
          200,
        );
      }),
    );
    final sessions = AnonymousSessions(transport, credentials);
    await sessions.loginAccount('same@example.org', 'Password 123');
    expect(sessions.profileId, 'registered');
  });
}
