import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/privacy/profile_privacy.dart';
import 'package:eunora/features/profile/pages/profile_data_page.dart';
import 'package:eunora/features/profile/profile.dart'
    show EunoraProfileToggleRow;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

const base = 'https://example.test/api/v1';
const owner = 'owner-a';
const receipt = {
  'receipt_id': 'receipt-1',
  'completed_at': '2026-11-12T12:00:00Z',
};

class Harness {
  Harness(
    Future<http.Response> Function(http.Request) send, {
    MemoryCredentials? credentials,
    Future<void> Function()? clearMemory,
  }) {
    store = credentials ?? MemoryCredentials();
    store.value ??= jsonEncode({
      'token': newSessionToken(),
      'profile_id': owner,
    });
    final transport = ApiTransport(
      baseUrl: base,
      client: MockClient((request) async {
        requests.add(request);
        expect(request.body, isNot(contains('PRIVATE-NOTE')));
        expect(request.body, isNot(contains('PRIVATE-TITLE')));
        if (request.url.path.endsWith('/sessions/me')) {
          return http.Response(jsonEncode({'id': owner}), 200);
        }
        return send(request);
      }),
    );
    api = ApiClient(transport, AnonymousSessions(transport, store));
    privacy = ProfilePrivacy(
      api,
      eraseDevice: (value) async => erased.add(value),
      clearMemory: clearMemory,
    );
  }
  late final MemoryCredentials store;
  late final ApiClient api;
  late final ProfilePrivacy privacy;
  final requests = <http.Request>[];
  final erased = <String>[];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('lost DELETE response survives restart, recovers receipt and clears only own data', () async {
    final preferences = await SharedPreferences.getInstance();
    final ownKeys = [
      'eunora.content.$base.$owner.goals.1',
      'eunora.wellbeing.$base.$owner',
      'eunora.usage-outbox.$base.$owner',
      'eunora.operations.$base.$owner',
      'eunora.operations.$base.$owner.versions',
      'eunora.pause-execution.$base.$owner',
      'eunora.intervention-action.$base.$owner.1',
    ];
    for (final key in ownKeys) {
      await preferences.setString(key, '{}');
    }
    final foreign = [
      'eunora.content.$base.owner-b.goals.1',
      'eunora.content.https://other.test/api/v1.$owner.goals.1',
    ];
    for (final key in foreign) {
      await preferences.setString(key, 'keep');
    }
    String? deletionKey;
    late Harness h;
    h = Harness((request) async {
      expect(request.method, 'DELETE');
      deletionKey = request.headers['X-Deletion-Key'];
      expect(deletionKey, startsWith('bd_'));
      final saved = jsonDecode((await h.store.read())!) as Json;
      expect((saved['profile_deletion'] as Json)['recovery_key'], deletionKey);
      throw http.ClientException('response lost after commit');
    });
    await h.api.sessions.restore();
    await h.privacy.deleteProfile();
    expect(h.privacy.pending, isTrue);
    expect(h.privacy.receipt, isNull);
    final before = h.requests.length;
    await expectLater(
      h.api.request('POST', 'usage-metrics', body: {}),
      throwsA(isA<SessionRecoveryException>()),
    );
    await expectLater(
      h.api.sessions.startNew(),
      throwsA(isA<SessionRecoveryException>()),
    );
    expect(h.requests.length, before);
    final restarted = Harness((request) async {
      expect(request.url.path, endsWith('/privacy/deletion-receipt'));
      expect(request.headers['X-Deletion-Key'], deletionKey);
      expect(request.headers['Authorization'], isNull);
      return http.Response(jsonEncode(receipt), 200);
    }, credentials: h.store);
    await restarted.privacy.restore();
    expect(restarted.requests, isEmpty);
    expect(restarted.erased, ['$base#$owner']);
    await restarted.privacy.retryDeletion();
    expect(restarted.privacy.pending, isFalse);
    expect(restarted.privacy.receipt, receipt);
    expect(h.store.value, isNull);
    expect(restarted.erased, everyElement('$base#$owner'));
    for (final key in ownKeys) {
      expect(preferences.containsKey(key), isFalse);
    }
    for (final key in foreign) {
      expect(preferences.getString(key), 'keep');
    }
    expect(
      preferences.getString('eunora.privacy-receipt.$base'),
      isNot(contains(deletionKey!)),
    );
  });

  test('offline before DELETE retries receipt 404 then original credential without new profile', () async {
    var offline = true;
    final h = Harness((request) async {
      if (offline) {
        throw http.ClientException('offline');
      }
      if (request.method == 'GET') {
        return http.Response('{}', 404);
      }
      expect(request.headers['Authorization'], startsWith('Bearer bd_'));
      return http.Response(jsonEncode(receipt), 200);
    });
    await h.privacy.deleteProfile();
    offline = false;
    await h.privacy.retryDeletion();
    expect(h.privacy.receipt, receipt);
    expect(h.requests.map((r) => r.method), ['DELETE', 'GET', 'DELETE']);
  });

  test('confirmed remote deletion finishes failed local cleanup offline after restart', () async {
    final h = Harness(
      (_) async => http.Response(jsonEncode(receipt), 200),
      clearMemory: () async {
        throw StateError('device storage unavailable');
      },
    );
    await h.privacy.deleteProfile();
    expect(h.privacy.pending, isTrue);
    expect(
      (jsonDecode(h.store.value!)['profile_deletion'] as Json)['phase'],
      'remote_completed',
    );
    final restarted = Harness((_) async {
      fail('No HTTP after durable confirmation');
    }, credentials: h.store);
    await restarted.privacy.restore();
    expect(restarted.privacy.receipt, receipt);
    expect(restarted.privacy.pending, isFalse);
    expect(restarted.store.value, isNull);
  });

  test(
    '401 plus absent receipt never invents success or recreates a profile',
    () async {
      final h = Harness(
        (request) async =>
            http.Response('{}', request.method == 'DELETE' ? 401 : 404),
      );
      await h.privacy.deleteProfile();
      await h.privacy.retryDeletion();
      expect(h.privacy.pending, isTrue);
      expect(h.privacy.receipt, isNull);
      expect(h.store.value, isNotNull);
      expect(
        h.requests.any((r) => r.url.path.endsWith('/sessions/anonymous')),
        isFalse,
      );
    },
  );

  test('export adds notes and labels only on explicit choice and only to the local file', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'eunora.wellbeing.$base.$owner',
      jsonEncode({
        'entries': [
          {
            'id': '1',
            'recorded_at': '2026-11-12T10:00:00Z',
            'time_zone': 'UTC',
            'mood': 3,
            'energy': 4,
            'note': 'PRIVATE-NOTE',
          },
        ],
      }),
    );
    await prefs.setString(
      'eunora.content.$base.$owner.goals.1',
      '{"title":"PRIVATE-TITLE"}',
    );
    await prefs.setString(
      'eunora.content.$base.$owner.focus_messages.free',
      '{"text":"PRIVATE-FOCUS"}',
    );
    await prefs.setString(
      'eunora.content.$base.owner-b.goals.1',
      '{"title":"FOREIGN"}',
    );
    await prefs.setString(
      'eunora.content.$base.$owner.client_ids.1',
      '{"token":"SECRET-ID"}',
    );
    final h = Harness((request) async {
      expect(request.method, 'GET');
      expect(request.body, isEmpty);
      return http.Response(
        jsonEncode({
          'version': 'eunora-profile-export-v1',
          'profile_id': owner,
          'data': {
            'wellbeing_check_ins': [
              {'id': 'remote-check-in', 'mood': 5, 'energy': 2},
            ],
          },
        }),
        200,
      );
    });
    final plain = await h.privacy.exportJson();
    expect(plain, isNot(contains('PRIVATE-')));
    final decoded = jsonDecode(plain) as Json;
    final local = (decoded['device'] as Json)['wellbeing_check_ins'] as List;
    expect(local.single['id'], '1');
    expect(local.single['mood'], 3);
    expect(local.single['energy'], 4);
    expect((local.single as Json).containsKey('note'), isFalse);
    expect(
      ((decoded['remote'] as Json)['data'] as Json)['wellbeing_check_ins'],
      [
        {'id': 'remote-check-in', 'mood': 5, 'energy': 2},
      ],
    );
    final optedIn = await h.privacy.exportJson(includeLocalTexts: true);
    expect(optedIn, contains('PRIVATE-NOTE'));
    expect(optedIn, contains('PRIVATE-TITLE'));
    expect(optedIn, contains('PRIVATE-FOCUS'));
    expect(optedIn, isNot(contains('FOREIGN')));
    expect(optedIn, isNot(contains('SECRET-ID')));
    expect(optedIn, isNot(contains(jsonDecode(h.store.value!)['token'])));
  });

  testWidgets(
    'privacy, confirmation and recovery render at 320px without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final h = Harness((_) async {
        throw http.ClientException('offline');
      });
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraProfileDataPage(
            privacy: h.privacy,
            section: ProfileDataSection.download,
          ),
        ),
      );
      expect(
        tester
            .widget<EunoraProfileToggleRow>(
              find.byKey(const Key('export-local-texts')),
            )
            .value,
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraProfileDataPage(
            privacy: h.privacy,
            section: ProfileDataSection.deletion,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('delete-profile')),
        300,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
          find.byKey(const Key('delete-profile')),
        )
            .onPressed,
        isNull,
      );

      final acknowledgment =
      find.byKey(const Key('acknowledge-profile-deletion'));

      await tester.ensureVisible(acknowledgment);
      await tester.tap(acknowledgment);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('delete-profile')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-profile')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('confirm-profile-deletion')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('retry-profile-deletion')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
