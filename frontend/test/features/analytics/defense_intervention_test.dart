import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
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
    testWidgets(
      'one request button requests a notice without opening the detail: $hasMetric',
      (tester) async {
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
                fail('The demo must not wait for capture.');
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byKey(const Key('test-intervention-notification'));
        expect(button, findsOneWidget);
        expect(find.text('Demostración inmediata'), findsNothing);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(requests, hasLength(1));
        expect(
          requests.single['statement_key'],
          'eunora.social_media.care_for_time.v1',
        );
        expect(noticeRequests, hasMetric ? 1 : 0);
        expect(find.byType(EunoraMiIntencionPage), findsOneWidget);
        expect(find.text('Sugerencia de Eunora'), findsNothing);
        expect(localDemos, hasLength(hasMetric ? 0 : 1));
        if (!hasMetric) expect(localDemos.single.title, selected.title);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('onboarding does not offer the request button', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: EunoraOnboardingAccompanimentPage()),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('test-intervention-notification')),
      findsNothing,
    );
    expect(find.text('Demostración inmediata'), findsNothing);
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
