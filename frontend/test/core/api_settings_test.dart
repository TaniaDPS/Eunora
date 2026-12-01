import 'dart:convert';

import 'package:eunora/app/api_onboarding_gate.dart';
import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/intentions/domain/intention_repository.dart';
import 'package:eunora/features/profile/pages/api_settings_page.dart';
import 'package:eunora/features/profile/profile.dart'
    show EunoraProfileToggleRow;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

class SettingsServer {
  final preferences = <String, dynamic>{
    'suggestions_enabled': true,
    'intention_deviation_enabled': true,
    'support_style': 'brief',
    'notifications_enabled': false,
    'max_per_24_hours': 4,
    'paused_until': null,
    'quiet_start': '22:00:00',
    'quiet_end': '08:00:00',
    'time_zone': 'America/Santiago',
  };
  final consent = <String, bool>{
    'usage_metrics_processing': false,
    'model_training': false,
  };
  final actions = <String, String>{};
  final stale = <String>{};
  final writes = <Json>[];
  List<String> areas = [];
  String version = 'consent-v1';
  bool loseConsentResponse = false;
  bool failPreferences = false;
  bool offline = false;
  int? preferencesReadStatus;
  Future<void> Function()? beforeConsentRead;
  bool failConsentWrite = false;
  Json? intention;
  late final api = ApiClient(
    transport,
    AnonymousSessions(transport, MemoryCredentials()),
  );
  late final settings = ApiSettings(api);
  late final transport = ApiTransport(
    baseUrl: 'http://settings/api/v1',
    client: MockClient((request) async {
      if (offline) throw http.ClientException('offline');
      final path = request.url.path;
      http.Response json(Object? body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
      if (path.endsWith('/sessions/anonymous')) {
        return json({'profile_id': 'profile'}, 201);
      }
      if (path.endsWith('/sessions/me')) return json({'id': 'profile'});
      if (path.endsWith('/privacy/consents')) {
        await beforeConsentRead?.call();
        return json([
          for (final entry in consent.entries)
            {
              'consent_type': entry.key,
              'is_active': entry.value,
              'is_current': !stale.contains(entry.key),
              'last_action': actions[entry.key],
              'required_notice_version': version,
            },
        ]);
      }
      if (path.endsWith('/privacy/consent-events')) {
        if (failConsentWrite) {
          throw http.ClientException('consent POST offline');
        }
        final body = jsonDecode(request.body) as Json;
        writes.add(body);
        final type = body['consent_type'] as String;
        actions[type] = body['action'] as String;
        consent[type] = body['action'] == 'granted';
        stale.remove(type);
        if (loseConsentResponse) {
          loseConsentResponse = false;
          throw http.ClientException('response lost');
        }
        return json(body, 201);
      }
      if (path.endsWith('/intervention-preferences')) {
        if (request.method == 'GET' && preferencesReadStatus != null) {
          return json({}, preferencesReadStatus!);
        }
        if (request.method == 'PATCH') {
          if (failPreferences) return json({}, 503);
          final body = jsonDecode(request.body) as Json;
          writes.add(body);
          preferences.addAll(body);
        }
        return json(preferences);
      }
      if (path.endsWith('/improvement-areas')) {
        areas = List<String>.from(
          (jsonDecode(request.body) as Json)['improvement_areas'] as List,
        );
        return json({'improvement_areas': areas});
      }
      if (path.endsWith('/guiding-intentions/current')) {
        return intention == null ? json({}, 404) : json(intention);
      }
      if (path.endsWith('/guiding-intentions')) {
        intention = jsonDecode(request.body) as Json;
        writes.add(intention!);
        return json(intention, 201);
      }
      throw StateError('unexpected $path');
    }),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'onboarding survives a partial failure and a new repository instance',
    () async {
      final server = SettingsServer();
      final draft = <String, dynamic>{
        'frequency': 'calm',
        'improvement_areas': ['rest', 'focus'],
        'time_zone': 'America/Santiago',
      };
      await server.settings.prepareOnboarding(draft);
      server.failPreferences = true;
      await expectLater(
        server.settings.saveOnboarding(draft),
        throwsA(isA<ApiException>()),
      );
      final restarted = ApiSettings(server.api);
      expect(await restarted.pendingOnboarding(), draft);
      server.failPreferences = false;
      await restarted.saveOnboarding((await restarted.pendingOnboarding())!);
      expect(await restarted.pendingOnboarding(), isNull);
      expect(server.areas, ['rest', 'focus']);
      expect(server.preferences['max_per_24_hours'], 1);
      expect(server.preferences['quiet_start'], '22:00:00');
      expect(server.consent.values, everyElement(isFalse));
      await ApiIntentionRepository(
        server.api,
        LocalContent(server.api),
      ).saveSelection(
        const IntentionSelection(
          categoryId: 'descanso',
          title: 'Texto privado',
        ),
      );
      expect(server.intention!['suggestion_frequency'], 'calm');
      expect(jsonEncode(server.writes).contains('Texto privado'), isFalse);
    },
  );

  test(
    'lost consent response is reconciled without granting another purpose',
    () async {
      final server = SettingsServer()..loseConsentResponse = true;
      await expectLater(
        server.settings.setConsent(
          'model_training',
          true,
          noticeVersion: 'consent-v1',
        ),
        throwsA(isA<ApiException>()),
      );
      await ApiSettings(server.api)
          .setConsent('model_training', true, noticeVersion: 'consent-v1');
      expect(server.writes, hasLength(1));
      expect(server.consent['model_training'], isTrue);
      expect(
        (await server.settings.consents()).singleWhere(
          (s) => s['consent_type'] == 'usage_metrics_processing',
        )['is_active'],
        isFalse,
      );
    },
  );

  test('a changed notice requires another explicit choice', () async {
    final server = SettingsServer()..version = 'consent-v2';
    await expectLater(
      server.settings.setConsent(
        'usage_metrics_processing',
        true,
        noticeVersion: 'consent-v1',
      ),
      throwsA(isA<ApiException>()),
    );
    expect(server.writes, isEmpty);
    await server.settings.setConsent(
      'usage_metrics_processing',
      true,
      noticeVersion: 'consent-v2',
    );
    expect(
      (await server.settings.consents()).singleWhere(
        (s) => s['consent_type'] == 'usage_metrics_processing',
      )['is_active'],
      isTrue,
    );
  });

  test(
    'active consent with an outdated notice is renewed by explicit acceptance',
    () async {
      final server = SettingsServer()..version = 'consent-v2';
      server.consent['model_training'] = true;
      server.actions['model_training'] = 'granted';
      server.stale.add('model_training');
      await server.settings.setConsent(
        'model_training',
        true,
        noticeVersion: 'consent-v2',
      );
      expect(server.writes, [
        {
          'consent_type': 'model_training',
          'action': 'granted',
          'notice_version': 'consent-v2',
        },
      ]);
      expect(server.stale, isEmpty);
    },
  );

  test('active current consent does not create another grant', () async {
    final server = SettingsServer();
    server.consent['model_training'] = true;
    server.actions['model_training'] = 'granted';
    await server.settings.setConsent(
      'model_training',
      true,
      noticeVersion: 'consent-v1',
    );
    expect(server.writes, isEmpty);
  });

  test('intention activation preserves the current chosen frequency', () async {
    final server = SettingsServer()
      ..intention = {'suggestion_frequency': 'frequent'};
    await ApiIntentionRepository(
      server.api,
      LocalContent(server.api),
    ).saveSelection(
      const IntentionSelection(categoryId: 'enfoque', title: 'Estudiar'),
    );
    expect(server.intention!['suggestion_frequency'], 'frequent');
  });

  testWidgets(
    'settings send only changed fields and persist across reopening',
    (tester) async {
      final server = SettingsServer();
      await tester.pumpWidget(
        MaterialApp(home: EunoraApiSettingsPage(settings: server.settings)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-suggestions_enabled')));
      final save = find.byKey(const Key('settings-save'));
      await tester.scrollUntilVisible(
        save,
        250,
        scrollable: find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(server.writes, [
        {'suggestions_enabled': false},
      ]);
      expect(server.preferences['quiet_start'], '22:00:00');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraApiSettingsPage(settings: ApiSettings(server.api)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EunoraProfileToggleRow>(
              find.byKey(const Key('settings-suggestions_enabled')),
            )
            .value,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'resumed onboarding offers independent consents without enabling either',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final server = SettingsServer();
      await server.settings.prepareOnboarding({
        'frequency': 'calm',
        'improvement_areas': ['rest'],
        'time_zone': 'America/Santiago',
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ApiOnboardingGate(
            settings: ApiSettings(server.api),
            child: const Scaffold(body: Text('Producto')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tus elecciones'), findsOneWidget);
      for (final type in server.consent.keys) {
        await tester.scrollUntilVisible(
          find.byKey(Key('consent-$type')),
          200,
          scrollable: find
              .descendant(
                of: find.byType(SingleChildScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<EunoraProfileToggleRow>(find.byKey(Key('consent-$type')))
              .value,
          isFalse,
        );
      }
      final save = find.byKey(const Key('settings-save'));
      await tester.scrollUntilVisible(
        save,
        250,
        scrollable: find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(await server.settings.pendingOnboarding(), isNull);
      await tester.pumpAndSettle();
      expect(find.text('Producto'), findsOneWidget);
      expect(server.consent.values, everyElement(isFalse));
      expect(server.preferences['max_per_24_hours'], 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'consent UI grants processing only and confirms the server state',
    (tester) async {
      final server = SettingsServer();
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraApiSettingsPage(
            settings: server.settings,
            section: ApiSettingsSection.privacy,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('consent-usage_metrics_processing')),
          matching: find.byType(Switch),
        ),
      );
      final save = find.byKey(const Key('settings-save'));
      await tester.scrollUntilVisible(
        save,
        250,
        scrollable: find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(server.consent, {
        'usage_metrics_processing': true,
        'model_training': false,
      });
      expect(tester.takeException(), isNull);
    },
  );
  for (final outcome in [
    'success',
    'preflight_failure',
    'post_failure',
    'already_revoked',
  ]) {
    test('revocation balances preflight and POST guards: $outcome', () async {
      final server = SettingsServer();
      await server.api.sessions.connect();
      server.consent['usage_metrics_processing'] = outcome != 'already_revoked';
      if (outcome == 'already_revoked') {
        server.actions['usage_metrics_processing'] = 'revoked';
      }
      var depth = 0, starts = 0, finishes = 0;
      server.api.beforeReminderWrite = () async {
        depth++;
        starts++;
      };
      server.api.afterReminderWrite =
          ({required bool success, required bool mutation}) {
            expect(mutation, isTrue);
            depth--;
            finishes++;
            expect(depth, greaterThanOrEqualTo(0));
          };
      server.beforeConsentRead = () async {
        expect(depth, 1, reason: 'The preflight must already be guarded');
        if (outcome == 'preflight_failure') {
          throw http.ClientException('consent GET offline');
        }
      };
      server.failConsentWrite = outcome == 'post_failure';
      final operation = server.settings.setConsent(
        'usage_metrics_processing',
        false,
        noticeVersion: 'consent-v1',
      );
      if (outcome.endsWith('failure')) {
        await expectLater(operation, throwsA(isA<ApiException>()));
      } else {
        await operation;
      }
      expect(depth, 0);
      expect(finishes, starts);
      expect(
        starts,
        outcome == 'preflight_failure' || outcome == 'already_revoked' ? 1 : 2,
      );
      if (outcome == 'preflight_failure' || outcome == 'already_revoked') {
        expect(server.writes, isEmpty);
      }
    });
  }
}
