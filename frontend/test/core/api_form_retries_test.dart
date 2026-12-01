import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/goals/pages/analytics_goal_editor_page.dart';
import 'package:eunora/features/habits/pages/agregar_habito_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

/// Commits each client UUID once, then loses one chosen creation response.
class CreationServer {
  CreationServer(this.loseResponseFor);
  final String loseResponseFor;
  bool lost = false;
  final habits = <String, Json>{};
  final goals = <String, Json>{};
  final tasks = <String, Json>{};
  final requests = <String, List<String>>{};
  late final transport = ApiTransport(
    baseUrl: 'http://api/api/v1',
    client: MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1/', '');
      if (path == 'sessions/me') return http.Response('{"id":"profile"}', 200);
      if (request.method == 'GET' && path == 'habits') {
        return http.Response(jsonEncode(habits.values.toList()), 200);
      }
      if (request.method == 'PATCH' && path.startsWith('habits/')) {
        final row = habits.values.firstWhere(
          (h) => path == 'habits/${h['id']}',
        );
        row.addAll(jsonDecode(request.body) as Json);
        return http.Response(jsonEncode(row), 200);
      }
      if (request.method == 'GET' && path.endsWith('/tasks')) {
        final goalId = path.split('/')[1];
        return http.Response(
          jsonEncode(
            tasks.values.where((t) => t['goal_id'] == goalId).toList(),
          ),
          200,
        );
      }
      if (request.method == 'PATCH' && path.contains('/tasks/')) {
        return http.Response('{}', 200);
      }
      if (request.method == 'POST') {
        final body = jsonDecode(request.body) as Json;
        final kind = path.endsWith('/tasks') ? 'tasks' : path;
        final field = switch (kind) {
          'habits' => 'client_habit_id',
          'goals' => 'client_goal_id',
          'tasks' => 'client_task_id',
          _ => throw StateError('Unexpected creation'),
        };
        final clientId = body[field] as String;
        (requests[kind] ??= []).add(clientId);
        final resources = switch (kind) {
          'habits' => habits,
          'goals' => goals,
          _ => tasks,
        };
        final replay = resources.containsKey(clientId);
        final row = resources.putIfAbsent(
          clientId,
          () => {
            ...body,
            'id':
                '00000000-0000-4000-8000-${(resources.length + 1).toString().padLeft(12, '0')}',
            if (kind == 'tasks') 'goal_id': path.split('/')[1],
          },
        );
        if (!lost && kind == loseResponseFor) {
          lost = true;
          throw http.ClientException('response lost after commit');
        }
        return http.Response(jsonEncode(row), replay ? 200 : 201);
      }
      throw StateError('Unexpected ${request.method} $path');
    }),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> openForm(WidgetTester tester, Widget form) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => form),
                ),
                child: const Text('Abrir formulario'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir formulario'));
    await tester.pumpAndSettle();
  }

  ApiClient api(CreationServer server) {
    final store = MemoryCredentials()
      ..value = jsonEncode({
        'token': newSessionToken(),
        'profile_id': 'profile',
      });
    return ApiClient(
      server.transport,
      AnonymousSessions(server.transport, store),
    );
  }

  Future<void> save(WidgetTester tester, String key) async {
    await tester.pump();
    final button = find.byKey(ValueKey(key));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'habit form retries the committed draft without creating another habit',
    (tester) async {
      final server = CreationServer('habits');
      final client = api(server);
      await openForm(
        tester,
        EunoraAgregarHabitoPage(
          habitRepository: ApiHabitRepository(client, LocalContent(client)),
          onTabSelected: (_) {},
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey('add_habit_title')),
        'Caminar',
      );
      await save(tester, 'add_habit_save');
      expect(
        find.text('No pudimos guardar el hábito. Inténtalo nuevamente.'),
        findsOneWidget,
      );
      expect(server.habits, hasLength(1));
      await save(tester, 'add_habit_save');
      expect(find.byType(EunoraAgregarHabitoPage), findsNothing);
      expect(server.requests['habits'], hasLength(1));
      expect(server.requests['habits']!.toSet(), hasLength(1));
      expect(server.habits, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  for (final lostResponse in ['goals', 'tasks']) {
    testWidgets(
      'goal form retries after committed $lostResponse response is lost without duplicating goal or tasks',
      (tester) async {
        final server = CreationServer(lostResponse);
        final client = api(server);
        await openForm(
          tester,
          EunoraGoalEditorPage(
            repository: ApiGoalsRepository(client, LocalContent(client)),
            onTabSelected: (_) {},
          ),
        );
        await tester.enterText(
          find.byKey(const ValueKey('goal_title_field')),
          'Leer',
        );
        final addStep = find.byKey(const ValueKey('goal_add_step'));
        await tester.ensureVisible(addStep);
        await tester.tap(addStep);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField).at(1),
          'Leer diez páginas',
        );
        await save(tester, 'goal_save');
        expect(find.text('No se pudo guardar el objetivo.'), findsOneWidget);
        expect(server.goals, hasLength(1));
        expect(server.tasks.length, lostResponse == 'tasks' ? 1 : 0);
        await tester.pump(const Duration(seconds: 5));
        await save(tester, 'goal_save');
        expect(find.byType(EunoraGoalEditorPage), findsNothing);
        expect(server.requests['goals'], hasLength(2));
        expect(server.requests['goals']!.toSet(), hasLength(1));
        expect(server.requests['tasks']!.toSet(), hasLength(1));
        expect(server.goals, hasLength(1));
        expect(server.tasks, hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
