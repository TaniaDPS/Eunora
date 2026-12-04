import 'dart:async';
import 'dart:convert';

import 'package:eunora/features/auth/auth.dart';
import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/config/app_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

const password = 'Una clave privada de 16';

class AccountServer {
  final tokens = <String, String>{};
  final names = <String, String>{};
  final requests = <http.Request>[];
  bool lostLogin = false;
  String? loginErrorCode;
  int? accountLookupStatus;
  bool accountLookupOffline = false;
  http.Response reply(Object? data, [int status = 200]) => http.Response(
    jsonEncode(data),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  Future<http.Response> send(http.Request r) async {
    requests.add(r);
    final path = r.url.path.split('/api/v1/').last;
    final token = r.headers['authorization']?.replaceFirst('Bearer ', '');
    final body = r.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(r.body) as Json;
    if (path == 'sessions/anonymous') {
      tokens[body['client_session_token'] as String] = 'anonymous';
      return reply({'profile_id': 'anonymous'}, 201);
    }
    if (path == 'auth/login') {
      if (loginErrorCode != null) {
        return reply({
          'error': {'code': loginErrorCode},
        }, 401);
      }
      if (body['password'] != password) {
        return reply({
          'error': {'message': 'Correo o contraseña incorrectos.'},
        }, 401);
      }
      tokens[body['client_session_token'] as String] = 'account';
      if (lostLogin) {
        lostLogin = false;
        throw http.ClientException('lost login response');
      }
      return reply({
        'profile_id': 'account',
        'email': 'persona@example.org',
        'session_token': body['client_session_token'],
      });
    }
    if (path == 'auth/me') {
      if (accountLookupOffline) {
        throw http.ClientException('account lookup offline');
      }
      if (accountLookupStatus != null) return reply({}, accountLookupStatus!);
    }
    if (!tokens.containsKey(token)) return reply({}, 401);
    if (path == 'auth/email-verification/status') {
      return reply({'enabled': false, 'verified': false});
    }
    if (path == 'auth/register') {
      if (body['display_name'] is String) {
        names[tokens[token]!] = body['display_name'] as String;
      }
      return reply({'profile_id': tokens[token], 'email': body['email']}, 201);
    }
    if (path == 'auth/me') {
      return reply({
        'profile_id': tokens[token],
        'email': 'persona@example.org',
      });
    }
    if (path == 'sessions/me' && r.method == 'DELETE') {
      tokens.remove(token);
      return http.Response('', 204);
    }
    if (path == 'sessions/me') {
      return reply({
        'id': tokens[token],
        if (names.containsKey(tokens[token]))
          'display_name': names[tokens[token]],
      });
    }
    if (path == 'profiles/me/display-name') {
      final owner = tokens[token]!;
      names[owner] = body['display_name'] as String;
      return reply({'id': owner, 'display_name': names[owner]});
    }
    throw StateError('Unexpected ${r.method} $path');
  }

  ApiClient api(MemoryCredentials credentials) {
    final t = ApiTransport(
      baseUrl: 'http://accounts/api/v1',
      client: MockClient(send),
    );
    return ApiClient(t, AnonymousSessions(t, credentials));
  }
}

class FailingAccountCredentials extends MemoryCredentials {
  bool failNextWrite = false;

  @override
  Future<void> write(String value) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('Credential storage unavailable');
    }
    await super.write(value);
  }
}

class LateAccountServer extends AccountServer {
  String? acceptOnRejectedRetry;

  @override
  Future<http.Response> send(http.Request request) async {
    final response = await super.send(request);
    if (request.url.path.endsWith('/auth/login') &&
        response.statusCode == 401 &&
        acceptOnRejectedRetry != null) {
      tokens[acceptOnRejectedRetry!] = 'account';
      acceptOnRejectedRetry = null;
    }
    return response;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'normal startup selects real API rather than demo data',
    () => expect(AppConfig.dataMode, 'api'),
  );
  test(
    'registration links the current profile and persists no password',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      await api.sessions.registerAccount('persona@example.org', password);
      expect(api.sessions.profileId, 'anonymous');
      expect(api.sessions.accountEmail, 'persona@example.org');
      expect(credentials.value, isNot(contains(password)));
      final restored = server.api(credentials);
      expect(await restored.sessions.restore(), true);
      expect(restored.sessions.accountEmail, 'persona@example.org');
    },
  );
  test(
    'login recovers the same account after logout and stops old writes',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      final queue = DurableOperations(api);
      addTearDown(queue.dispose);
      await api.sessions.connect();
      var cleared = 0;
      api.sessions.beforeAccountChange = () async {
        cleared++;
      };
      await api.sessions.loginAccount('persona@example.org', password);
      expect(api.sessions.profileId, 'account');
      expect(cleared, 1);
      expect(queue.stopped, false);
      await api.sessions.logoutAccount();
      await api.sessions.loginAccount('persona@example.org', password);
      expect(api.sessions.profileId, 'account');
      expect(queue.stopped, false);
      expect(credentials.value, isNot(contains(password)));
    },
  );
  test(
    'lost login acknowledgement recovers on restart with its stable token',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      await api.sessions.connect();
      server.lostLogin = true;
      await expectLater(
        api.sessions.loginAccount('persona@example.org', password),
        throwsA(isA<ApiException>()),
      );
      final pending = jsonDecode(credentials.value!) as Json;
      expect(pending['account_candidate'], isNotNull);
      await expectLater(
        api.request('GET', 'sessions/me'),
        throwsA(isA<SessionRecoveryException>()),
      );
      expect(
        api.sessions.profileId,
        'anonymous',
        reason:
            'Background API calls cannot silently change the active account.',
      );
      expect(credentials.value, isNot(contains(password)));
      final restored = server.api(credentials);
      expect(await restored.sessions.restore(), true);
      expect(restored.sessions.profileId, 'account');
      expect(
        (jsonDecode(credentials.value!) as Json)['token'],
        pending['account_candidate'],
      );
      expect(
        server.requests.where((r) => r.url.path.endsWith('/auth/login')).length,
        1,
      );
    },
  );

  test(
    'failed account cleanup stays blocked and recovers after restart',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      await api.sessions.connect();
      api.sessions.beforeAccountChange = () async {
        throw StateError('Local cleanup unavailable');
      };
      await expectLater(
        api.sessions.loginAccount('persona@example.org', password),
        throwsStateError,
      );
      expect(api.sessions.profileId, 'anonymous');
      expect(api.sessions.accountEmail, isNull);
      final pending = jsonDecode(credentials.value!) as Json;
      expect(pending['account_change'], {'previous_profile_id': 'anonymous'});
      final requestsBefore = server.requests.length;
      await expectLater(
        api.request('GET', 'sessions/me'),
        throwsA(isA<SessionRecoveryException>()),
      );
      await expectLater(
        api.sessions.localProfileId(),
        throwsA(isA<SessionRecoveryException>()),
      );
      expect(server.requests.length, requestsBefore);
      api.sessions.invalidate();
      await expectLater(
        api.sessions.startNew(),
        throwsA(isA<SessionRecoveryException>()),
      );
      await expectLater(
        api.sessions.prepareProfileDeletion(),
        throwsA(isA<SessionRecoveryException>()),
      );
      expect(jsonDecode(credentials.value!), pending);

      final restarted = server.api(credentials);
      var cleanups = 0;
      restarted.sessions.beforeAccountChange = () async {
        cleanups++;
      };
      expect(await restarted.sessions.restore(), true);
      expect(cleanups, 1);
      expect(restarted.sessions.profileId, 'account');
      expect(restarted.sessions.accountEmail, 'persona@example.org');
      final accepted = jsonDecode(credentials.value!) as Json;
      expect(accepted['token'], pending['token']);
      expect(accepted.containsKey('account_change'), false);
      expect(
        server.requests.where((r) => r.url.path.endsWith('/auth/login')),
        hasLength(1),
      );
    },
  );

  test(
    'requests cannot use the new account while cleanup is in progress',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      final queue = DurableOperations(api);
      addTearDown(queue.dispose);
      await api.sessions.connect();
      final entered = Completer<void>(), release = Completer<void>();
      api.sessions.beforeAccountChange = () async {
        entered.complete();
        await release.future;
      };
      final login = api.sessions.loginAccount('persona@example.org', password);
      await entered.future;
      try {
        await expectLater(
          api.request('GET', 'sessions/me').timeout(const Duration(seconds: 2)),
          throwsA(isA<SessionRecoveryException>()),
        );
        expect(api.sessions.profileId, 'anonymous');
      } finally {
        release.complete();
        await login;
      }
      expect(api.sessions.profileId, 'account');
      expect(queue.stopped, false);
      expect(await api.request('GET', 'sessions/me'), {'id': 'account'});
    },
  );

  test(
    'failed final credential write preserves account cleanup recovery',
    () async {
      final server = AccountServer();
      final credentials = FailingAccountCredentials();
      final api = server.api(credentials);
      await api.sessions.connect();
      var cleanups = 0;
      api.sessions.beforeAccountChange = () async {
        cleanups++;
        credentials.failNextWrite = true;
      };
      await expectLater(
        api.sessions.loginAccount('persona@example.org', password),
        throwsStateError,
      );
      expect(api.sessions.profileId, 'anonymous');
      expect(
        (jsonDecode(credentials.value!) as Json)['account_change'],
        isNotNull,
      );
      final restarted = server.api(credentials);
      restarted.sessions.beforeAccountChange = () async {
        cleanups++;
      };
      expect(await restarted.sessions.restore(), true);
      expect(cleanups, 2);
      expect(restarted.sessions.profileId, 'account');
      expect(
        (jsonDecode(credentials.value!) as Json).containsKey('account_change'),
        false,
      );
    },
  );

  test(
    'failed login queue recovery can be retried without another login POST',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      await api.sessions.connect();
      var cleanups = 0;
      api.sessions.beforeAccountChange = () async {
        cleanups++;
      };
      api.sessions.afterAccountLogin = (_) async {
        throw StateError('Queue storage unavailable');
      };
      await expectLater(
        api.sessions.loginAccount('persona@example.org', password),
        throwsStateError,
      );
      expect(api.sessions.profileId, 'anonymous');
      expect(
        (jsonDecode(credentials.value!) as Json)['account_change'],
        isNotNull,
      );
      api.sessions.afterAccountLogin = (owner) async {
        expect(owner, 'account');
      };
      await api.sessions.loginAccount('persona@example.org', password);
      expect(cleanups, 2);
      expect(api.sessions.profileId, 'account');
      expect(
        server.requests.where((r) => r.url.path.endsWith('/auth/login')),
        hasLength(1),
      );
    },
  );

  test(
    'wrong-password retry recovers an already accepted stable login',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      await api.sessions.connect();
      server.lostLogin = true;
      await expectLater(
        api.sessions.loginAccount('persona@example.org', password),
        throwsA(isA<ApiException>()),
      );
      final candidate =
          (jsonDecode(credentials.value!) as Json)['account_candidate'];
      await api.sessions.loginAccount(
        'persona@example.org',
        'Wrong password 123',
      );
      expect(api.sessions.profileId, 'account');
      expect((jsonDecode(credentials.value!) as Json)['token'], candidate);
      expect(
        server.tokens.values.where((owner) => owner == 'account'),
        hasLength(1),
      );
      expect(
        server.requests.where((r) => r.url.path.endsWith('/auth/login')),
        hasLength(1),
      );
      expect(credentials.value, isNot(contains('Wrong password 123')));
    },
  );

  for (final status in [null, 429, 503]) {
    test(
      'unavailable account reconciliation ($status) preserves its candidate',
      () async {
        final server = AccountServer(), credentials = MemoryCredentials();
        final api = server.api(credentials);
        await api.sessions.connect();
        server.lostLogin = true;
        await expectLater(
          api.sessions.loginAccount('persona@example.org', password),
          throwsA(isA<ApiException>()),
        );
        final pending = credentials.value;
        server.accountLookupOffline = status == null;
        server.accountLookupStatus = status;
        await expectLater(
          api.sessions.loginAccount(
            'persona@example.org',
            'Wrong password 123',
          ),
          throwsA(isA<ApiException>()),
        );
        expect(credentials.value, pending);
        expect(api.sessions.profileId, 'anonymous');
        expect(
          server.requests.where((r) => r.url.path.endsWith('/auth/login')),
          hasLength(1),
        );
        server.accountLookupOffline = false;
        server.accountLookupStatus = null;
        expect(await api.sessions.restore(), true);
        expect(api.sessions.profileId, 'account');
        expect(
          server.tokens.values.where((owner) => owner == 'account'),
          hasLength(1),
        );
      },
    );
  }

  test(
    'an accepted pending login cannot be replaced with another email',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      await api.sessions.connect();
      server.lostLogin = true;
      await expectLater(
        api.sessions.loginAccount('persona@example.org', password),
        throwsA(isA<ApiException>()),
      );
      final pending = credentials.value;
      await expectLater(
        api.sessions.loginAccount('other@example.org', password),
        throwsA(
          isA<ApiException>().having((error) => error.status, 'status', 409),
        ),
      );
      expect(credentials.value, pending);
      expect(api.sessions.profileId, 'anonymous');
      await api.sessions.loginAccount('persona@example.org', password);
      expect(
        server.tokens.values.where((owner) => owner == 'account'),
        hasLength(1),
      );
    },
  );

  test(
    'rejected retry reconciles a login accepted after its preflight',
    () async {
      final server = LateAccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      await api.sessions.connect();
      server.lostLogin = true;
      await expectLater(
        api.sessions.loginAccount('persona@example.org', password),
        throwsA(isA<ApiException>()),
      );
      final candidate =
          (jsonDecode(credentials.value!) as Json)['account_candidate']
              as String;
      server.tokens.remove(candidate);
      server.acceptOnRejectedRetry = candidate;
      await api.sessions.loginAccount(
        'persona@example.org',
        'Wrong password 123',
      );
      expect(api.sessions.profileId, 'account');
      expect((jsonDecode(credentials.value!) as Json)['token'], candidate);
      expect(
        server.tokens.values.where((owner) => owner == 'account'),
        hasLength(1),
      );
    },
  );

  test(
    'forgetting a deleted account also clears its visible identity',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      await api.sessions.loginAccount('persona@example.org', password);
      await api.sessions.forgetDeletedProfile();
      expect(api.sessions.accountEmail, isNull);
      expect(api.sessions.profileId, isNull);
      expect(credentials.value, isNull);
    },
  );

  test(
    'incorrect credentials preserve pending operations of the current profile',
    () async {
      final server = AccountServer(), credentials = MemoryCredentials();
      final api = server.api(credentials);
      await api.sessions.connect();
      final queue = DurableOperations(api);
      addTearDown(queue.dispose);
      queue.register('local.pending', (_) async {
        throw const ApiException(null, 'offline');
      });
      await expectLater(
        queue.run('local.pending', {}),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        api.sessions.loginAccount('persona@example.org', 'Clave incorrecta'),
        throwsA(isA<ApiException>()),
      );
      expect(queue.stopped, false);
      expect(queue.entries.single['state'], 'pending');
      expect(
        (jsonDecode(credentials.value!) as Json)['profile_id'],
        'anonymous',
      );
    },
  );
  testWidgets('invalid login cannot create a simulated successful account', (
    tester,
  ) async {
    final server = AccountServer(), credentials = MemoryCredentials();
    final api = server.api(credentials);
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingSignInPage(
          onLogin: api.sessions.loginAccount,
          onFinished: (_) => completed = true,
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('sign-in-email-field')),
      'persona@example.org',
    );
    await tester.enterText(
      find.byKey(const Key('sign-in-password-field')),
      'Otra contraseña',
    );
    await tester.tap(find.byKey(const Key('sign-in-submit')));
    await tester.pumpAndSettle();
    expect(completed, false);
    expect(api.sessions.accountEmail, isNull);
    expect(find.text('Correo o contraseña incorrectos.'), findsOneWidget);
    expect(credentials.value, isNot(contains('Otra contraseña')));
  });
  for (final entry in {
    'account_not_found': 'Este correo no está registrado.',
    'incorrect_password': 'La contraseña es incorrecta.',
    'account_uses_google':
        'Esta cuenta utiliza Google. Inicia sesión con Google.',
  }.entries) {
    testWidgets('login shows ${entry.key} without accepting a session', (
      tester,
    ) async {
      final server = AccountServer()..loginErrorCode = entry.key;
      final api = server.api(MemoryCredentials());
      var completed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraOnboardingSignInPage(
            onLogin: api.sessions.loginAccount,
            onFinished: (_) => completed = true,
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('sign-in-email-field')),
        'persona@example.org',
      );
      await tester.enterText(
        find.byKey(const Key('sign-in-password-field')),
        'Otra contraseña',
      );
      await tester.tap(find.byKey(const Key('sign-in-submit')));
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(completed, isFalse);
      expect(api.sessions.accountEmail, isNull);
    });
  }
}
