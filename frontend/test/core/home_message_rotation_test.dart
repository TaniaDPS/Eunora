import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_context_support.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

class HomeMessagesHarness {
  HomeMessagesHarness() {
    final transport = ApiTransport(
      baseUrl: 'http://api/api/v1',
      client: MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        Object? value;
        if (path.endsWith('/sessions/me')) {
          value = {'id': profile};
        } else if (path.endsWith('/sessions/anonymous')) {
          value = {'profile_id': profile};
        } else if (path.endsWith('/guiding-intentions/current')) {
          value = {'id': 'intention', 'area': area};
        } else if (path.endsWith('/personal-messages')) {
          await beforeMessages?.call();
          value = messages;
        } else {
          throw StateError('Unexpected path: $path');
        }
        return http.Response(
          jsonEncode(value),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    api = ApiClient(
      transport,
      AnonymousSessions(transport, MemoryCredentials()),
    );
    support = ApiContextSupport(api);
  }
  String profile = 'owner';
  String area = 'focus_study';
  List<Json> messages = [
    {
      'id': 'a',
      'content': 'Mi mensaje a',
      'active': true,
      'triggers': ['start'],
      'intention_id': null,
      'goal_id': null,
    },
    {
      'id': 'b',
      'content': 'Mi mensaje b',
      'active': true,
      'triggers': ['start'],
      'intention_id': 'intention',
      'goal_id': null,
    },
  ];
  final requests = <http.Request>[];
  Future<void> Function()? beforeMessages;
  late ApiClient api;
  late ApiContextSupport support;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'Home cycles personal messages without spending intervention deliveries',
    () async {
      final h = HomeMessagesHarness();
      await h.api.sessions.connect();
      for (final expected in [
        'Mi mensaje a',
        'Mi mensaje b',
        'Puedes retomar a tu ritmo.',
        'Una cosa a la vez también es avanzar.',
        'Vuelve a lo que elegiste, sin exigirte hacerlo perfecto.',
        'Empieza por un paso pequeño y concreto.',
        'Mi mensaje a',
      ]) {
        final data = await h.support.loadHome();
        expect(data.message, expected);
      }
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.endsWith('.support.deliveries')),
        isEmpty,
      );
      expect(
        h.requests.where(
          (r) =>
              r.method != 'GET' && !r.url.path.endsWith('/sessions/anonymous'),
        ),
        isEmpty,
      );
    },
  );
  test('Home mixes defaults with personal messages and rereads edits and disabling', () async {
    final h = HomeMessagesHarness()..messages.removeLast();
    await h.api.sessions.connect();

    expect((await h.support.loadHome()).message, 'Mi mensaje a');
    h.messages.single['content'] = 'Editado';

    for (final expected in [
      'Puedes retomar a tu ritmo.',
      'Una cosa a la vez también es avanzar.',
      'Vuelve a lo que elegiste, sin exigirte hacerlo perfecto.',
      'Empieza por un paso pequeño y concreto.',
      'Editado',
    ]) {
      expect((await h.support.loadHome()).message, expected);
    }

    h.messages.single['active'] = false;

    for (var i = 0; i < 5; i++) {
      final data = await h.support.loadHome();
      expect(data.messageReason, 'home_default');
      expect(data.message, isNot('Editado'));
      expect(data.message, isNot('Mi mensaje a'));
    }
  });
  test(
    'Home ignores foreign intentions and intervention-only messages',
    () async {
      final h = HomeMessagesHarness();
      h.messages[0]['intention_id'] = 'other';
      h.messages[1]['triggers'] = ['intervention'];
      await h.api.sessions.connect();
      expect(
        (await (h.support as dynamic).loadHome()).messageReason,
        'home_default',
      );
    },
  );
  test('Home defaults rotate and follow the current intention', () async {
    final h = HomeMessagesHarness()..messages = [];
    await h.api.sessions.connect();
    final first = await (h.support as dynamic).loadHome();
    final next = await (h.support as dynamic).loadHome();
    expect(first.message, isNot(next.message));
    h.area = 'rest';
    expect((await h.support.loadHome()).message, 'Puedes retomar a tu ritmo.');
    expect(
      (await (h.support as dynamic).loadHome()).message,
      'Puedes dejar algo para mañana.',
    );
  });
  test('Home rejects a response after changing profile', () async {
    final h = HomeMessagesHarness();
    await h.api.sessions.connect();
    h.beforeMessages = () async {
      await h.api.sessions.forgetDeletedProfile();
    };
    await expectLater((h.support as dynamic).loadHome(), throwsException);
  });
}
