import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/config/app_config.dart';
import 'package:eunora/features/intentions/intentions.dart';
import 'package:eunora/features/onboarding/pages/onboarding_accompaniment_page.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../core/api_client_test.dart' show MemoryCredentials;

import 'package:eunora/features/messages_interventions/data/demo/defense_interventions_repository.dart';
import 'package:eunora/features/messages_interventions/domain/messages_interventions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final hasMetric in [true, false]) {
    testWidgets('real request never falls back to a demo: $hasMetric', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final credentials = MemoryCredentials()
        ..value = jsonEncode({
          'token': newSessionToken(),
          'profile_id': 'owner-a',
        });
      final requests = <Json>[];
      final transport = ApiTransport(
        baseUrl: 'http://api/api/v1',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/sessions/me')) {
            return http.Response('{"id":"owner-a"}', 200);
          }
          expect(request.url.path, endsWith('/interventions/requested'));
          requests.add(jsonDecode(request.body) as Json);
          return hasMetric
              ? http.Response('{"id":"real-intervention"}', 201)
              : http.Response(
                  '{"error":{"code":"no_available_usage_metric"}}',
                  409,
                );
        }),
      );
      final api = ApiClient(
        transport,
        AnonymousSessions(transport, credentials),
      );
      const selected = IntentionSelection(
        categoryId: 'redes',
        title: 'Cuidar el tiempo que paso en el teléfono',
      );
      final localDemos = <IntentionSelection>[];
      var noticeRequests = 0;
      var syncAttempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraMiIntencionPage(
            repository: InMemoryIntentionRepository(selected),
            requestApi: api,
            onDefenseDemo: (selection) async {
              localDemos.add(selection);
            },
            onRequested: () {
              noticeRequests++;
            },
            syncExistingUsage: () async {
              syncAttempts++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('test-intervention-notification'));
      expect(button, AppConfig.defenseMode ? findsNothing : findsOneWidget);
      expect(
        find.byKey(const Key('defense-demo-notification')),
        AppConfig.defenseMode ? findsOneWidget : findsNothing,
      );
      if (AppConfig.defenseMode) {
        expect(requests, isEmpty);
        expect(syncAttempts, 0);
        expect(noticeRequests, 0);
        expect(localDemos, isEmpty);
        expect(tester.takeException(), isNull);
        return;
      }
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      final retryExpected = !hasMetric;
      expect(requests, hasLength(retryExpected ? 2 : 1));
      expect(syncAttempts, retryExpected ? 1 : 0);
      expect(
        requests.map((request) => request['statement_key']),
        everyElement('eunora.social_media.care_for_time.v1'),
      );
      if (retryExpected) {
        expect(
          requests.last['client_request_id'],
          requests.first['client_request_id'],
        );
        expect(find.textContaining('Usa alguna aplicación'), findsOneWidget);
      }
      expect(noticeRequests, hasMetric ? 1 : 0);
      expect(find.byType(EunoraMiIntencionPage), findsOneWidget);
      expect(find.text('Sugerencia de Eunora'), findsNothing);
      expect(localDemos, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('explicit local demo does not request metrics or consent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final credentials = MemoryCredentials();
    var networkCalls = 0;
    final transport = ApiTransport(
      baseUrl: 'http://api/api/v1',
      client: MockClient((_) async {
        networkCalls++;
        throw StateError('The local demo must not call the API.');
      }),
    );
    final api = ApiClient(transport, AnonymousSessions(transport, credentials));
    const selected = IntentionSelection(
      categoryId: 'redes',
      title: 'Cuidar el tiempo que paso en el teléfono',
    );
    final localDemos = <IntentionSelection>[];
    var syncAttempts = 0;
    var realNotices = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraMiIntencionPage(
          repository: InMemoryIntentionRepository(selected),
          requestApi: api,
          onDefenseDemo: (selection) async {
            localDemos.add(selection);
          },
          onRequested: () => realNotices++,
          syncExistingUsage: () async {
            syncAttempts++;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final demo = find.byKey(const Key('defense-demo-notification'));
    expect(demo, AppConfig.defenseMode ? findsOneWidget : findsNothing);
    expect(
      find.byKey(const Key('test-intervention-notification')),
      AppConfig.defenseMode ? findsNothing : findsOneWidget,
    );
    if (AppConfig.defenseMode) {
      await tester.ensureVisible(demo);
      await tester.tap(demo);
      await tester.pumpAndSettle();
      expect(localDemos.single.title, selected.title);
    } else {
      expect(localDemos, isEmpty);
    }
    expect(networkCalls, 0);
    expect(syncAttempts, 0);
    expect(realNotices, 0);
    expect(find.byType(EunoraMiIntencionPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('onboarding does not offer the request button', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: EunoraOnboardingAccompanimentPage()),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('test-intervention-notification')),
      findsNothing,
    );
    expect(find.byKey(const Key('defense-demo-notification')), findsNothing);
  });
  test(
    'all preset messages and local feedback remain isolated by owner',
    () async {
      final repo = DefenseInterventionsRepository('owner-a');
      final other = DefenseInterventionsRepository('owner-b');
      for (final key in intentionPresetKeys.values.expand((keys) => keys)) {
        final item = await repo.create(key);
        expect(item.title, isNotEmpty);
        expect(item.recommendedExerciseId, isIn(['screenBreak', 'breathing']));
        await repo.updateIntervention(
          item.copyWith(status: EunoraInterventionStatus.accepted),
        );
        await repo.saveInterventionFeedback(item.id, 'useful', false);
        final restored = await DefenseInterventionsRepository('owner-a')
            .loadIntervention(item.id);
        expect(restored.status, EunoraInterventionStatus.accepted);
        expect(restored.feedbackRating, 'useful');
        expect(await other.loadInterventions(), isEmpty);
      }
    },
  );
  test('postponement is saved for ten minutes', () async {
    final repo = DefenseInterventionsRepository('owner-a');
    final item = await repo.create('eunora.rest.make_space.v1');
    final due = DateTime.now().add(const Duration(minutes: 10));
    await repo.updateIntervention(
      item.copyWith(
        status: EunoraInterventionStatus.postponed,
        postponedUntil: due,
      ),
    );
    final saved = await repo.loadIntervention(item.id);
    expect(
      saved.canRespondAt(due.subtract(const Duration(seconds: 1))),
      isFalse,
    );
    expect(saved.canRespondAt(due), isTrue);
  });
}
