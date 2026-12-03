import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'api_client_test.dart' show MemoryCredentials;

class FailingCredentials extends MemoryCredentials {
  bool failNextWrite = false;
  @override
  Future<void> write(String value) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('secure storage unavailable');
    }
    await super.write(value);
  }
}

class SessionServer {
  final profiles = <String, String>{};
  final names = <String, String>{};
  final active = <String>{};
  int rotations = 0;
  int revocations = 0;
  bool offline = false;
  bool loseCreation = false;
  bool loseRotation = false;
  bool loseRevocation = false;
  void Function()? afterRotation;
  Future<http.Response> Function(http.Request)? onAuthenticatedRequest;
  late final client = MockClient(_respond);
  late final transport = ApiTransport(
    baseUrl: 'http://api/api/v1',
    client: client,
  );

  Future<http.Response> _respond(http.Request request) async {
    if (offline) throw http.ClientException('offline');
    final path = request.url.path;
    final token = request.headers['Authorization']?.substring(7);
    if (request.method == 'POST' && path.endsWith('/sessions/anonymous')) {
      final body = jsonDecode(request.body) as Json;
      final credential = body['client_session_token'] as String;
      final profile = profiles.putIfAbsent(
        credential,
        () => 'profile-${profiles.length}',
      );
      active.add(credential);
      if (loseCreation) {
        loseCreation = false;
        throw http.ClientException('response lost after commit');
      }
      return http.Response(jsonEncode({'profile_id': profile}), 201);
    }
    if (!active.contains(token)) return http.Response('{}', 401);
    if (request.method == 'GET' && path.endsWith('/sessions/me')) {
      return http.Response(
        jsonEncode({
          'id': profiles[token],
          if (names.containsKey(profiles[token]))
            'display_name': names[profiles[token]],
        }),
        200,
      );
    }
    if (request.method == 'PUT' && path.endsWith('/profiles/me/display-name')) {
      final id = profiles[token]!;
      names[id] = (jsonDecode(request.body) as Json)['display_name'] as String;
      return http.Response(
        jsonEncode({'id': id, 'display_name': names[id]}),
        200,
      );
    }
    if (request.method == 'POST' && path.endsWith('/sessions/me/rotate')) {
      final next =
          (jsonDecode(request.body) as Json)['new_session_token'] as String;
      profiles[next] = profiles[token]!;
      active
        ..remove(token)
        ..add(next);
      rotations++;
      afterRotation?.call();
      if (loseRotation) {
        loseRotation = false;
        throw http.ClientException('rotation response lost');
      }
      return http.Response(jsonEncode({'profile_id': profiles[next]}), 200);
    }
    if (request.method == 'DELETE' && path.endsWith('/sessions/me')) {
      active.remove(token);
      revocations++;
      if (loseRevocation) {
        loseRevocation = false;
        throw http.ClientException('revocation response lost');
      }
      return http.Response('', 204);
    }
    final handler = onAuthenticatedRequest;
    if (handler != null) return handler(request);
    throw StateError('unexpected route: ${request.method} $path');
  }
}

void main() {
  test(
    'successful revocation notifies exactly once even when repeated',
    () async {
      final server = SessionServer();
      final session = AnonymousSessions(server.transport, MemoryCredentials());
      await session.connect();
      var notifications = 0;
      session.addListener(() => notifications++);
      await session.revoke();
      expect(notifications, 1);
      await session.revoke();
      await expectLater(
        session.restore(),
        throwsA(isA<SessionRecoveryException>()),
      );
      expect(notifications, 1);
      expect(server.revocations, 1);
    },
  );
  test(
    'three restarts and a network interruption preserve one profile',
    () async {
      final server = SessionServer();
      final store = MemoryCredentials();
      final first = AnonymousSessions(server.transport, store);
      await first.connect();
      final profile = first.profileId;
      for (var restart = 0; restart < 3; restart++) {
        final session = AnonymousSessions(server.transport, store);
        if (restart == 1) {
          server.offline = true;
          final saved = store.value;
          await expectLater(session.restore(), throwsA(isA<ApiException>()));
          expect(store.value, saved);
          server.offline = false;
        }
        expect(await session.restore(), isTrue);
        expect(session.profileId, profile);
      }
      expect(server.profiles.values.toSet(), {profile});
    },
  );

  test(
    'restart recovers an acknowledged creation whose response was lost',
    () async {
      final server = SessionServer()..loseCreation = true;
      final store = MemoryCredentials();
      await expectLater(
        AnonymousSessions(server.transport, store).connect(),
        throwsA(isA<ApiException>()),
      );
      final token = (jsonDecode(store.value!) as Json)['token'];
      final restarted = AnonymousSessions(server.transport, store);
      expect(await restarted.restore(), isTrue);
      expect((jsonDecode(store.value!) as Json)['token'], token);
      expect(server.profiles, hasLength(1));
    },
  );

  test(
    'rotation response lost after commit is recovered with the next token',
    () async {
      final server = SessionServer()..loseRotation = true;
      final store = MemoryCredentials();
      final session = AnonymousSessions(server.transport, store);
      final old = await session.connect();
      final profile = session.profileId;
      await expectLater(session.rotate(), throwsA(isA<ApiException>()));
      final pending = (jsonDecode(store.value!) as Json)['pending_rotation'];
      expect(pending, isNot(old));
      final restarted = AnonymousSessions(server.transport, store);
      expect(await restarted.restore(), isTrue);
      expect(restarted.profileId, profile);
      expect(await restarted.connect(), pending);
      expect(server.rotations, 1);
      expect(server.active, {pending});
    },
  );

  test(
    'rotation write failure after server commit keeps a recoverable journal',
    () async {
      final server = SessionServer();
      final store = FailingCredentials();
      final session = AnonymousSessions(server.transport, store);
      await session.connect();
      server.afterRotation = () => store.failNextWrite = true;
      await expectLater(session.rotate(), throwsStateError);
      expect((jsonDecode(store.value!) as Json)['pending_rotation'], isNotNull);
      final restarted = AnonymousSessions(server.transport, store);
      expect(await restarted.restore(), isTrue);
      expect(server.rotations, 1);
    },
  );

  test('cannot rotate before safely storing the next credential', () async {
    final server = SessionServer();
    final store = FailingCredentials();
    final session = AnonymousSessions(server.transport, store);
    final old = await session.connect();
    // _connect is cached; the next write is the rotation journal.
    store.failNextWrite = true;
    await expectLater(session.rotate(), throwsStateError);
    expect(server.rotations, 0);
    expect(await session.connect(), old);
  });

  test(
    'lost revocation response never restores or replaces the closed profile',
    () async {
      final server = SessionServer()..loseRevocation = true;
      final store = MemoryCredentials();
      final session = AnonymousSessions(server.transport, store);
      await session.connect();
      await expectLater(session.revoke(), throwsA(isA<ApiException>()));
      expect((jsonDecode(store.value!) as Json)['revocation_pending'], isTrue);
      final restarted = AnonymousSessions(server.transport, store);
      await expectLater(
        restarted.restore(),
        throwsA(isA<SessionRecoveryException>()),
      );
      expect((jsonDecode(store.value!) as Json)['revoked'], isTrue);
      expect(server.revocations, 1);
      expect(server.profiles, hasLength(1));
      expect(restarted.canStartNew, isTrue);
      await restarted.startNew();
      expect(await restarted.restore(), isFalse);
      expect(
        server.profiles,
        hasLength(1),
      ); // No POST until explicit onboarding.
    },
  );

  test('corrupt or incomplete credentials are kept and never create another profile', () async {
    for (final saved in ['broken json', '{}', '{"profile_id":"old"}']) {
      final server = SessionServer();
      final store = MemoryCredentials()..value = saved;
      final session = AnonymousSessions(server.transport, store);
      await expectLater(
        session.restore(),
        throwsA(isA<SessionRecoveryException>()),
      );
      expect(store.value, saved);
      expect(server.profiles, isEmpty);
    }
  });

  test(
    'a rejected credential does not silently create or discard a profile',
    () async {
      final server = SessionServer();
      final store = MemoryCredentials();
      final initial = AnonymousSessions(server.transport, store);
      await initial.connect();
      final saved = store.value;
      server.active.clear();
      final restarted = AnonymousSessions(server.transport, store);
      await expectLater(
        restarted.restore(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)),
      );
      expect(store.value, saved);
      expect(server.profiles, hasLength(1));
    },
  );
}
