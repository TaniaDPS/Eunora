import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/goals/domain/goals_data.dart';
import 'package:eunora/features/messages_interventions/domain/messages_interventions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'goal labels stay local and retried saves reuse the same client UUID',
    () async {
      final clientIds = <String>[];
      final transport = ApiTransport(
        baseUrl: 'http://api/api/v1',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/sessions/anonymous')) {
            return http.Response('{"profile_id":"p"}', 201);
          }
          if (request.method == 'GET') return http.Response('[]', 200);
          final body = jsonDecode(request.body) as Json;
          expect(request.body.contains('Título privado'), isFalse);
          expect(body.keys, containsAll(['client_goal_id', 'label_kind']));
          expect(body['label_kind'], 'custom_local');
          clientIds.add(body['client_goal_id'] as String);
          return http.Response(
            '{"id":"00000000-0000-4000-8000-000000000010"}',
            201,
          );
        }),
      );
      final api = ApiClient(
        transport,
        AnonymousSessions(transport, MemoryCredentials()),
      );
      final local = LocalContent(api);
      final goals = ApiGoalsRepository(api, local);
      const goal = EunoraGoal(
        id: 'local-goal',
        title: 'Título privado',
        category: GoalCategory.personal,
        duration: GoalDuration.noDate,
        steps: [],
      );
      await goals.saveGoal(goal);
      await goals.saveGoal(goal);
      expect(clientIds[0], clientIds[1]);
      expect((await local.read('goals', clientIds.first))['title'], goal.title);
    },
  );

  test(
    'personal message translates triggers and passes real owned references',
    () async {
      const intentionId = '00000000-0000-4000-8000-000000000011';
      final transport = ApiTransport(
        baseUrl: 'http://api/api/v1',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/sessions/anonymous')) {
            return http.Response('{"profile_id":"p"}', 201);
          }
          expect(request.method, 'POST');
          expect(request.url.path, endsWith('/personal-messages'));
          final body = jsonDecode(request.body) as Json;
          expect(body['content'], 'Un paso a la vez');
          expect(body['triggers'], ['start', 'intention_deviation']);
          expect(body['intention_id'], intentionId);
          expect(body.containsKey('text'), isFalse);
          expect(request.headers['Authorization'], startsWith('Bearer bd_'));
          return http.Response('{"id":"message"}', 201);
        }),
      );
      final api = ApiClient(
        transport,
        AnonymousSessions(transport, MemoryCredentials()),
      );
      await ApiMessagesRepository(api, LocalContent(api)).saveMessage(
        const EunoraMessage(
          id: 'new-message',
          text: 'Un paso a la vez',
          active: true,
          intentionId: intentionId,
          triggers: {
            EunoraMessageTrigger.home,
            EunoraMessageTrigger.intentionDrift,
          },
        ),
      );
    },
  );
}
