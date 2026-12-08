import 'dart:convert';

import 'package:eunora/app/api_onboarding_gate.dart';
import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/intentions/domain/intention_repository.dart';
import 'package:eunora/features/intentions/domain/intention_catalog.dart';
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
    'max_per_24_hours': 2,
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
  final consentEvents = <String, Json>{};
  final stale = <String>{};
  final writes = <Json>[];
  final requestedInterventions = <Json>[];
  List<String> areas = [];
  String version = 'consent-v1';
  String wellbeingVersion = 'wellbeing-v2';
  bool loseConsentResponse = false;
  bool failPreferences = false;
  bool versionedPreferences = false;
  int areaWrites = 0;
  String? preferenceIfMatch;
  bool offline = false;
  int? preferencesReadStatus;
  Future<void> Function()? beforeConsentRead;
  bool failConsentWrite = false;
  Json? intention;
  bool loseIntentionResponse = false;
  int intentionActivations = 0;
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
              'required_notice_version': entry.key == 'wellbeing_history'
                  ? wellbeingVersion
                  : version,
            },
        ]);
      }
      if (path.endsWith('/privacy/consent-events')) {
        if (failConsentWrite) {
          throw http.ClientException('consent POST offline');
        }
        final body = jsonDecode(request.body) as Json;
        final clientId = body['client_event_id'] as String?;
        if (clientId != null && consentEvents.containsKey(clientId)) {
          return json(consentEvents[clientId]);
        }
        if (clientId != null) consentEvents[clientId] = body;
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
      if (path.endsWith('/interventions/requested') &&
          request.method == 'POST') {
        final body = jsonDecode(request.body) as Json;
        requestedInterventions.add(body);
        return json({'id': body['client_request_id']}, 201);
      }
      if (path.endsWith('/intervention-preferences')) {
        if (request.method == 'GET' && preferencesReadStatus != null) {
          return json({}, preferencesReadStatus!);
        }
        if (versionedPreferences) {
          preferences['updated_at'] = '2026-12-03T12:00:00Z';
        }
        if (request.method == 'PATCH') {
          preferenceIfMatch = request.headers['if-match'];
          if (versionedPreferences &&
              preferenceIfMatch != '"2026-12-03T12:00:00Z"') {
            return json({}, 409);
          }
          if (failPreferences) return json({}, 503);
          final body = jsonDecode(request.body) as Json;
          writes.add(body);
          preferences.addAll(body);
        }
        return json(preferences);
      }
      if (path.endsWith('/improvement-areas')) {
        if (request.method == 'GET') return json({}, 405);
        areaWrites++;
        areas = List<String>.from(
          (jsonDecode(request.body) as Json)['improvement_areas'] as List,
        );
        return json({'improvement_areas': areas});
      }
      if (path.endsWith('/guiding-intentions/current')) {
        return intention == null ? json({}, 404) : json(intention);
      }
      if (path.endsWith('/guiding-intentions')) {
        final body = jsonDecode(request.body) as Json;
        if (intention?['client_guiding_intention_id'] ==
            body['client_guiding_intention_id']) {
          return json(intention, 200);
        }
        intentionActivations++;
        intention = {...body, 'id': 'intention-$intentionActivations'};
        writes.add(body);
        if (loseIntentionResponse) {
          loseIntentionResponse = false;
          throw http.ClientException('activation response lost');
        }
        return json(intention, 201);
      }
      throw StateError('unexpected $path');
    }),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Json dataDraft({String? owner, String? attempt, bool usage = true}) => {
    'profile_id': ?owner,
    'onboarding_attempt': ?attempt,
    'frequency': 'calm',
    'improvement_areas': ['focus'],
    'time_zone': 'America/Santiago',
    'consent_choices': {
      for (final entry in ApiSettings.onboardingConsentVersions.entries)
        entry.key: {
          'granted': entry.key == 'usage_metrics_processing' && usage,
          'notice_version': entry.value,
          if (entry.key == 'usage_metrics_processing' && usage)
            'client_event_id': '2b53575d-4066-4c05-a347-f1611bd42e41',
        },
    },
  };

  test('new-profile draft attaches only to its staged session', () async {
    final server = SettingsServer();
    final attempt = await server.api.sessions.stageNewProfileOnboarding();
    expect(attempt, isNotNull);
    await server.settings.prepareOnboarding(dataDraft(attempt: attempt));
    expect(await server.settings.pendingOnboarding(), isNull);
    await server.api.sessions.connect();
    final pending = (await server.settings.pendingOnboarding())!;
    expect(pending['profile_id'], 'profile');
    await server.settings.finishPreparedOnboarding(pending);
    expect(await server.settings.pendingOnboarding(), isNull);
    expect(server.consent['usage_metrics_processing'], isTrue);
    expect(server.consent['model_training'], isFalse);
    final usage = server.writes.singleWhere(
      (row) => row['consent_type'] == 'usage_metrics_processing',
    );
    expect(usage['notice_version'], ApiSettings.generalUsageNoticeVersion);
    expect(
      usage['presented_notice_version'],
      ApiSettings.generalUsageNoticeVersion,
    );
  });

  test('a historical draft cannot silently authorize daily usage', () async {
    final server = SettingsServer();
    await server.api.sessions.connect();
    final draft = dataDraft(owner: 'profile');
    final choice =
        (draft['consent_choices'] as Json)['usage_metrics_processing'] as Json;
    choice['notice_version'] = ApiSettings.focusUsageNoticeVersion;
    await server.settings.prepareOnboarding(draft);
    await expectLater(
      server.settings.finishPreparedOnboarding(draft),
      throwsA(isA<OnboardingNoticeChanged>()),
    );
    expect(server.writes, isEmpty);
  });

  test(
    'onboarding does not silently enable global phone notifications',
    () async {
      final server = SettingsServer();
      await server.api.sessions.connect();
      await server.settings.prepareOnboarding({
        ...dataDraft(owner: 'profile', usage: false),
        'notifications_enabled': true,
      });
      await server.settings.finishPreparedOnboarding(
        (await server.settings.pendingOnboarding())!,
      );
      expect(server.preferences['notifications_enabled'], isFalse);
    },
  );

  test(
    'automatic onboarding loads preference version before durable write',
    () async {
      final server = SettingsServer()..versionedPreferences = true;
      final queue = DurableOperations(server.api);
      addTearDown(queue.dispose);
      await server.api.sessions.connect();
      await server.settings.prepareOnboarding(dataDraft(owner: 'profile'));
      await server.settings.finishPreparedOnboarding(
        (await server.settings.pendingOnboarding())!,
      );
      expect(await server.settings.pendingOnboarding(), isNull);
      expect(server.preferenceIfMatch, '"2026-12-03T12:00:00Z"');
      expect(server.areaWrites, 1);
      expect(server.consent['usage_metrics_processing'], isTrue);
    },
  );

  test(
    'recover old ONB02 blocked checkpoint without repeating confirmed writes',
    () async {
      final server = SettingsServer()..versionedPreferences = true;
      final queue = DurableOperations(server.api);
      addTearDown(queue.dispose);
      await server.api.sessions.connect();
      final draft = {
        ...dataDraft(owner: 'profile', usage: false),
        'consents_confirmed': true,
      };
      await server.settings.prepareOnboarding(draft);
      // Simulate the previous flow: queued before ever reading preferences.
      await expectLater(
        server.settings.saveOnboarding(draft),
        throwsA(isA<ApiException>()),
      );
      expect(server.areaWrites, 1);
      expect(server.preferenceIfMatch, isNull);
      expect(queue.entries.single['state'], 'blocked');
      await server.settings.finishPreparedOnboarding(
        (await server.settings.pendingOnboarding())!,
      );
      expect(await server.settings.pendingOnboarding(), isNull);
      expect(server.areaWrites, 1);
      expect(server.preferenceIfMatch, '"2026-12-03T12:00:00Z"');
      expect(server.consent.values, everyElement(isFalse));
    },
  );

  test('unbound or foreign consent draft is never granted', () async {
    final server = SettingsServer();
    await server.api.sessions.connect();
    await expectLater(
      server.settings.prepareOnboarding(dataDraft(owner: 'other')),
      throwsA(isA<SessionRecoveryException>()),
    );
    await expectLater(
      server.settings.finishPreparedOnboarding(dataDraft(owner: 'other')),
      throwsA(isA<SessionRecoveryException>()),
    );
    expect(server.writes, isEmpty);
  });

  test('stale notice cannot be granted from a first-use draft', () async {
    final server = SettingsServer()..version = 'consent-v2';
    await server.api.sessions.connect();
    await server.settings.prepareOnboarding(dataDraft(owner: 'profile'));
    await expectLater(
      server.settings.finishPreparedOnboarding(
        (await server.settings.pendingOnboarding())!,
      ),
      throwsA(isA<OnboardingNoticeChanged>()),
    );
    expect(server.writes, isEmpty);
    expect(server.consent.values, everyElement(isFalse));
  });

  test(
    'lost grant response followed by revocation cannot restore the old grant',
    () async {
      final server = SettingsServer()..loseConsentResponse = true;
      await server.api.sessions.connect();
      await server.settings.prepareOnboarding(dataDraft(owner: 'profile'));
      await expectLater(
        server.settings.finishPreparedOnboarding(
          (await server.settings.pendingOnboarding())!,
        ),
        throwsA(isA<ApiException>()),
      );
      await server.settings.setConsent(
        'usage_metrics_processing',
        false,
        noticeVersion: 'consent-v1',
      );
      await server.settings.finishPreparedOnboarding(
        (await server.settings.pendingOnboarding())!,
      );
      expect(server.consent['usage_metrics_processing'], isFalse);
      // La concesión perdida y la revocación explícita quedan ambas
      // registradas para que la cola durable no pueda restaurar el permiso.
      expect(server.consentEvents, hasLength(2));
      expect(
        server.writes.where((row) => row['action'] == 'granted'),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'prepared choices complete automatically without second consent screen',
    (tester) async {
      final server = SettingsServer();
      await server.api.sessions.connect();
      await server.settings.prepareOnboarding(
        dataDraft(owner: 'profile', usage: false),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ApiOnboardingGate(
            settings: server.settings,
            child: const Scaffold(body: Text('Producto')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Producto'), findsOneWidget);
      expect(find.text('Tus elecciones'), findsNothing);
      expect(server.consent.values, everyElement(isFalse));
      expect(await server.settings.pendingOnboarding(), isNull);
      expect(tester.takeException(), isNull);
    },
  );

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
    'all fifteen catalog statements have distinct reversible server keys',
    () {
      final keys = <String>{};
      for (final area in intentionAreas) {
        for (final title in area.suggestions) {
          final key = intentionPresetKey(area.id, title)!;
          expect(key.length, lessThanOrEqualTo(64));
          expect(key, matches(RegExp(r'^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$')));
          expect(keys.add(key), isTrue);
          expect(intentionPresetTitle(area.id, key), title);
        }
      }
      expect(keys, hasLength(15));
    },
  );

  test(
    'onboarding persists exact preset and recovers a lost response',
    () async {
      final server = SettingsServer()..loseIntentionResponse = true;
      await server.api.sessions.connect();
      const title = 'Estudiar con más calma y atención';
      final draft = <String, dynamic>{
        'frequency': 'calm',
        'improvement_areas': ['focus'],
        'time_zone': 'America/Santiago',
        'guiding_intention': {
          'category': 'enfoque',
          'statement_key': intentionPresetKey('enfoque', title),
          'client_id': '2b53575d-4066-4c05-a347-f1611bd42e41',
        },
      };
      await server.settings.prepareOnboarding(draft);
      final pending = (await server.settings.pendingOnboarding())!;
      expect(pending['profile_id'], 'profile');
      await expectLater(
        server.settings.saveOnboarding(pending),
        throwsA(isA<ApiException>()),
      );
      final restarted = ApiSettings(server.api);
      expect(await restarted.pendingOnboarding(), pending);
      await restarted.saveOnboarding((await restarted.pendingOnboarding())!);
      expect(await restarted.pendingOnboarding(), isNull);
      expect(server.intentionActivations, 1);
      expect(server.intention!['statement_kind'], 'preset');
      expect(server.intention!['suggestion_frequency'], 'calm');
      expect(server.preferences['max_per_24_hours'], 1);
      expect(server.consent.values, everyElement(isFalse));
      expect(jsonEncode(server.writes).contains(title), isFalse);
      // Known preset title is reconstructed without a device-local label.
      SharedPreferences.setMockInitialValues({});
      final selection = await ApiIntentionRepository(
        server.api,
        LocalContent(server.api),
      ).loadSelection();
      expect(selection?.title, title);
      expect(selection?.categoryId, 'enfoque');
      expect(selection?.toActiveIntention().title, title);
    },
  );

  test(
    'a selected preset from Mi intención survives a fresh local cache',
    () async {
      final server = SettingsServer();
      final repository = ApiIntentionRepository(
        server.api,
        LocalContent(server.api),
      );
      const title = 'Tratarme con más paciencia';
      await repository.saveSelection(
        const IntentionSelection(categoryId: 'bienestar', title: title),
      );
      expect(server.intention!['statement_kind'], 'preset');
      expect(
        server.intention!['statement_key'],
        intentionPresetKey('bienestar', title),
      );
      SharedPreferences.setMockInitialValues({});
      final recovered = await ApiIntentionRepository(
        server.api,
        LocalContent(server.api),
      ).loadSelection();
      expect(recovered?.title, title);
    },
  );

  test('new onboarding rejects a draft from another profile', () async {
    final server = SettingsServer();
    await server.api.sessions.connect();
    final draft = <String, dynamic>{
      'profile_id': 'another-profile',
      'frequency': 'calm',
      'improvement_areas': ['focus'],
      'time_zone': 'America/Santiago',
      'guiding_intention': {
        'category': 'enfoque',
        'statement_key': intentionPresetKey(
          'enfoque',
          intentionAreas[1].suggestions[0],
        ),
        'client_id': '2b53575d-4066-4c05-a347-f1611bd42e41',
      },
    };
    await server.settings.prepareOnboarding(draft);
    expect(await server.settings.pendingOnboarding(), isNull);
    await expectLater(
      server.settings.saveOnboarding(draft),
      throwsA(isA<SessionRecoveryException>()),
    );
    expect(server.writes, isEmpty);
  });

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

  test('expanded usage grant needs the explicit bundled notice', () async {
    final server = SettingsServer();
    server.consent['usage_metrics_processing'] = true;
    await expectLater(
      server.settings.setConsent(
        'usage_metrics_processing',
        true,
        noticeVersion: ApiSettings.generalUsageNoticeVersion,
      ),
      throwsA(isA<ApiException>()),
    );
    expect(server.writes, isEmpty);
    await server.settings.setConsent(
      'usage_metrics_processing',
      true,
      noticeVersion: ApiSettings.generalUsageNoticeVersion,
      presentedGeneralUsage: true,
    );
    expect(server.writes.single['notice_version'], 'usage-general-v1');
    expect(
      server.writes.single['presented_notice_version'],
      'usage-general-v1',
    );
    expect(server.writes.single['consent_type'], 'usage_metrics_processing');
    expect(server.consent['model_training'], isFalse);
  });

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
      expect(server.writes, hasLength(1));
      expect(
        server.writes.single,
        containsPair('consent_type', 'model_training'),
      );
      expect(server.writes.single, containsPair('action', 'granted'));
      expect(
        server.writes.single,
        containsPair('notice_version', 'consent-v2'),
      );
      expect(server.writes.single['client_event_id'], isA<String>());
      expect(server.stale, isEmpty);
    },
  );

  test(
    'wellbeing grants identify the bundled notice and revocation does not',
    () async {
      final server = SettingsServer();
      server.consent['wellbeing_history'] = false;
      await server.settings.setConsent(
        'wellbeing_history',
        true,
        noticeVersion: 'wellbeing-v2',
      );
      expect(server.writes.single['presented_notice_version'], 'wellbeing-v2');
      await server.settings.setConsent(
        'wellbeing_history',
        false,
        noticeVersion: 'wellbeing-v1',
      );
      expect(server.writes.last['action'], 'revoked');
      expect(
        server.writes.last.containsKey('presented_notice_version'),
        isFalse,
      );
    },
  );

  test('onboarding sends its bundled wellbeing notice version', () async {
    final server = SettingsServer();
    server.consent['wellbeing_history'] = false;
    await server.api.sessions.connect();
    final draft = dataDraft(owner: 'profile', usage: false);
    final choices = draft['consent_choices'] as Json;
    choices['wellbeing_history'] = {
      'granted': true,
      'notice_version': 'wellbeing-v2',
      'client_event_id': '2b53575d-4066-4c05-a347-f1611bd42e41',
    };
    await server.settings.prepareOnboarding(draft);
    await server.settings.finishPreparedOnboarding(draft);
    final wellbeingGrant = server.writes.singleWhere(
      (row) =>
          row['consent_type'] == 'wellbeing_history' &&
          row['action'] == 'granted',
    );
    expect(wellbeingGrant['notice_version'], 'wellbeing-v2');
    expect(wellbeingGrant['presented_notice_version'], 'wellbeing-v2');
    expect(server.consent['wellbeing_history'], isTrue);
  });

  test(
    'wellbeing cannot grant a server version not bundled in the app',
    () async {
      final server = SettingsServer()..wellbeingVersion = 'wellbeing-v3';
      server.consent['wellbeing_history'] = false;
      await expectLater(
        server.settings.setConsent(
          'wellbeing_history',
          true,
          noticeVersion: 'wellbeing-v3',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(server.writes, isEmpty);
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
    for (final entry in {4: 'frequent', 2: 'balanced', 1: 'calm'}.entries) {
      final server = SettingsServer()
        ..intention = {'suggestion_frequency': 'frequent'};
      server.preferences['max_per_24_hours'] = entry.key;

      await ApiIntentionRepository(
        server.api,
        LocalContent(server.api),
      ).saveSelection(
        const IntentionSelection(categoryId: 'enfoque', title: 'Estudiar'),
      );

      expect(server.intention!['suggestion_frequency'], entry.value);
      expect(server.preferences['max_per_24_hours'], entry.key);
    }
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
      await server.api.sessions.connect();
      await server.settings.prepareOnboarding({
        'frequency': 'calm',
        'improvement_areas': ['rest'],
        'time_zone': 'America/Santiago',
        'guiding_intention': {
          'category': 'descanso',
          'statement_key': intentionPresetKey(
            'descanso',
            'Dar espacio a mis momentos de descanso',
          ),
          'client_id': '2b53575d-4066-4c05-a347-f1611bd42e41',
        },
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
      expect(server.intentionActivations, 1);
      expect(server.intention!['statement_kind'], 'preset');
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
      final grant = server.writes.singleWhere(
        (row) => row['consent_type'] == 'usage_metrics_processing',
      );
      expect(grant['notice_version'], ApiSettings.generalUsageNoticeVersion);
      expect(
        grant['presented_notice_version'],
        ApiSettings.generalUsageNoticeVersion,
      );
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
