import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/goals/domain/goals_data.dart';
import 'package:eunora/features/habits/domain/habit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

String serverId(int n) =>
    '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

class ProductServer {
  final goals = <String, Json>{};
  final tasks = <String, Json>{};
  final habits = <String, Json>{};
  final completions = <String, Json>{};
  final originals = <String, String>{};
  final requests = <http.Request>[];
  String? loseResponse;
  int? rejectWrites;
  int sequence = 0;

  http.Response response(Object? body, [int status = 200]) => http.Response(
    body == null ? '' : jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  http.Response page(Iterable<Json> rows, Uri url) {
    final offset = int.parse(url.queryParameters['offset'] ?? '0');
    final limit = int.parse(url.queryParameters['limit'] ?? '100');
    return response(rows.skip(offset).take(limit).toList());
  }

  Future<http.Response> send(http.Request request) async {
    requests.add(request);
    final path = request.url.path.replaceFirst('/api/v1/', '');
    if (path == 'sessions/anonymous') {
      return response({'profile_id': 'owner'}, 201);
    }
    expect(request.headers['Authorization'], startsWith('Bearer bd_'));
    if (path == 'sessions/me') return response({'id': 'owner'});
    if (request.method != 'GET' && rejectWrites != null) {
      return response({}, rejectWrites!);
    }
    final parts = path.split('/');
    final kind = parts.first;
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    final taskRoute =
        kind == 'goals' && parts.length >= 3 && parts[2] == 'tasks';
    final completionRoute =
        kind == 'habits' && parts.length >= 3 && parts[2] == 'completions';
    final resource = taskRoute
        ? tasks
        : completionRoute
        ? completions
        : kind == 'goals'
        ? goals
        : habits;
    final resourceKind = taskRoute
        ? 'tasks'
        : completionRoute
        ? 'completions'
        : kind;

    if (request.method == 'GET') {
      if (parts.length == 1) {
        return page(
          resource.values.where((v) => v['archived_at'] == null),
          request.url,
        );
      }
      if (parts.length == 3) {
        final key = taskRoute ? 'goal_id' : 'habit_id';
        return page(
          resource.values.where(
            (v) =>
                v[key] == parts[1] &&
                v['archived_at'] == null &&
                (!completionRoute ||
                    ((request.url.queryParameters['from'] == null ||
                            (v['completed_on'] as String).compareTo(
                                  request.url.queryParameters['from']!,
                                ) >=
                                0) &&
                        (request.url.queryParameters['to'] == null ||
                            (v['completed_on'] as String).compareTo(
                                  request.url.queryParameters['to']!,
                                ) <=
                                0))),
          ),
          request.url,
        );
      }
      final row = resource[parts.last];
      return row == null ? response({}, 404) : response(row);
    }
    if (request.method == 'POST') {
      final clientKey = switch (resourceKind) {
        'goals' => 'client_goal_id',
        'tasks' => 'client_task_id',
        'habits' => 'client_habit_id',
        _ => 'client_completion_id',
      };
      final fingerprintKey = '$resourceKind.${body[clientKey]}';
      if (originals.containsKey(fingerprintKey)) {
        if (originals[fingerprintKey] != request.body) return response({}, 409);
        final row = resource.values
            .where((r) => r[clientKey] == body[clientKey])
            .firstOrNull;
        if (row != null) return response(row);
      }
      if (completionRoute &&
          completions.values.any(
            (r) =>
                r['habit_id'] == parts[1] &&
                r['completed_on'] == body['completed_on'],
          )) {
        return response({}, 409);
      }
      originals[fingerprintKey] = request.body;
      final id = serverId(++sequence);
      final row = <String, dynamic>{
        ...body,
        'id': id,
        'archived_at': null,
        'completed_at': null,
        if (taskRoute) 'goal_id': parts[1],
        if (completionRoute) 'habit_id': parts[1],
      };
      resource[id] = row;
      if (loseResponse == resourceKind) {
        loseResponse = null;
        throw http.ClientException('response lost after commit');
      }
      return response(row, 201);
    }
    if (request.method == 'DELETE' && completionRoute) {
      final ids = completions.entries
          .where(
            (e) =>
                e.value['habit_id'] == parts[1] &&
                e.value['completed_on'] == parts.last,
          )
          .map((e) => e.key)
          .toList();
      for (final id in ids) {
        completions.remove(id);
      }
      return response(null, 204);
    }
    final row = resource[parts.last];
    if (row == null) return response({}, 404);
    if (request.method == 'DELETE') {
      row['archived_at'] ??= '2026-11-07T00:00:00Z';
      if (kind == 'habits') row['is_active'] = false;
      if (kind == 'goals' && !taskRoute) {
        for (final habit in habits.values.where(
          (h) => h['goal_id'] == row['id'],
        )) {
          habit['goal_id'] = null;
        }
      }
      return response(null, 204);
    }
    if (row['archived_at'] != null) return response({}, 409);
    final completed = body['is_completed'] as bool?;
    if (completed != null && completed != (row['completed_at'] != null)) {
      row['completed_at'] = completed
          ? DateTime.now().toUtc().toIso8601String()
          : null;
    }
    row.addAll({...body}..remove('is_completed'));
    return response(row);
  }
}

class ProductHarness {
  ProductHarness(this.server, {MemoryCredentials? credentials}) {
    this.credentials = credentials ?? MemoryCredentials();
    final transport = ApiTransport(
      baseUrl: 'http://product/api/v1',
      client: MockClient(server.send),
    );
    api = ApiClient(transport, AnonymousSessions(transport, this.credentials));
    local = LocalContent(api);
    goals = ApiGoalsRepository(api, local);
    habits = ApiHabitRepository(api, local);
  }
  final ProductServer server;
  late final MemoryCredentials credentials;
  late final ApiClient api;
  late final LocalContent local;
  late final ApiGoalsRepository goals;
  late final ApiHabitRepository habits;
}

EunoraGoal goalDraft({
  List<GoalStep> steps = const [
    GoalStep(id: 'step', title: 'Tarea privada', completed: true),
  ],
}) => EunoraGoal(
  id: 'draft',
  title: 'Objetivo privado',
  category: GoalCategory.study,
  duration: GoalDuration.date,
  deadline: DateTime(2027, 1, 15),
  supportMessage: 'Frase privada',
  steps: steps,
);

Habit habitDraft({
  String id = 'draft-habit',
  HabitFrequency frequency = HabitFrequency.daily,
  List<int> days = const [],
  String? goalId,
}) => Habit(
  id: id,
  title: 'Hábito privado',
  category: 'Estudio',
  frequency: frequency,
  targetPerWeek: frequency == HabitFrequency.specificDays ? days.length : 7,
  scheduledDays: days,
  relatedGoalId: goalId,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('habit creation replay after archive is rejected instead of reporting a successful save', () async {
    final server = ProductServer()..loseResponse = 'habits';
    final h = ProductHarness(server);
    await expectLater(
      h.habits.saveHabit(habitDraft()),
      throwsA(isA<ApiException>()),
    );
    final id = server.habits.keys.single;
    await h.habits.archiveHabit(id);
    final restarted = ProductHarness(server, credentials: h.credentials);
    await expectLater(
      restarted.habits.saveHabit(habitDraft()),
      throwsA(isA<ApiException>()),
    );
    expect(server.habits, hasLength(1));
    expect(server.habits[id]!['archived_at'], isNotNull);
    expect(await restarted.habits.loadHabits(), isEmpty);
  });

  test('saving a stale goal cannot recreate an archived server task under a new UUID', () async {
    final server = ProductServer();
    final h = ProductHarness(server);
    await h.goals.saveGoal(goalDraft());
    final stale = (await h.goals.loadGoals()).single;
    await h.api.request(
      'DELETE',
      'goals/${stale.id}/tasks/${stale.steps.single.id}',
    );
    final postsBefore = server.requests
        .where((r) => r.method == 'POST' && r.url.path.endsWith('/tasks'))
        .length;
    await expectLater(h.goals.saveGoal(stale), throwsA(isA<ApiException>()));
    expect(server.tasks, hasLength(1));
    expect(server.tasks.values.single['archived_at'], isNotNull);
    expect(
      server.requests.where(
        (r) => r.method == 'POST' && r.url.path.endsWith('/tasks'),
      ),
      hasLength(postsBefore),
    );
  });

  test('100 percent tasks stays active; explicit complete/reopen and private metadata survive recreation', () async {
    final server = ProductServer();
    final h = ProductHarness(server);
    await h.goals.saveGoal(goalDraft());
    final created = (await h.goals.loadGoals()).single;
    expect(created.completion, 1);
    expect(created.isCompleted, isFalse);
    await h.goals.setGoalCompleted(created.id, true);
    final timestamp = server.goals[created.id]!['completed_at'];
    await h.goals.setGoalCompleted(created.id, true);
    expect(server.goals[created.id]!['completed_at'], timestamp);
    final restarted = ProductHarness(server, credentials: h.credentials);
    final restored = (await restarted.goals.loadGoal(created.id))!;
    expect(restored.isCompleted, isTrue);
    expect(restored.title, 'Objetivo privado');
    expect(restored.deadline, DateTime(2027, 1, 15));
    expect(restored.supportMessage, 'Frase privada');
    await restarted.goals.setGoalCompleted(created.id, false);
    final reopened = (await restarted.goals.loadGoal(created.id))!;
    expect(reopened.isCompleted, isFalse);
    expect(reopened.completedSteps, 1);
    expect(
      server.requests
          .where((r) => r.method != 'GET')
          .every(
            (r) => !r.body.contains('privad') && !r.body.contains('deadline'),
          ),
      isTrue,
    );
  });

  test('task creation response lost then reordered retries reconcile by client UUID before patching', () async {
    final server = ProductServer()..loseResponse = 'tasks';
    final h = ProductHarness(server);
    final draft = goalDraft(
      steps: const [
        GoalStep(id: 'a', title: 'Primera'),
        GoalStep(id: 'b', title: 'Segunda'),
      ],
    );
    await expectLater(h.goals.saveGoal(draft), throwsA(isA<ApiException>()));
    final restarted = ProductHarness(server, credentials: h.credentials);
    await restarted.goals.saveGoal(
      draft.copyWith(steps: draft.steps.reversed.toList()),
    );
    expect(server.goals, hasLength(1));
    expect(server.tasks, hasLength(2));
    final loaded = (await restarted.goals.loadGoals()).single;
    final ordered = loaded.steps.toList()
      ..sort(
        (a, b) => (server.tasks[a.id]!['position'] as int).compareTo(
          server.tasks[b.id]!['position'] as int,
        ),
      );
    expect(ordered.map((s) => s.title), ['Segunda', 'Primera']);
    expect(
      server.requests.where(
        (r) => r.method == 'POST' && r.url.path.endsWith('/tasks'),
      ),
      hasLength(2),
    );
  });

  test('lost habit creation can change frequency on retry and lookup reaches the second page', () async {
    final server = ProductServer();
    for (var i = 0; i < 100; i++) {
      server.habits['seed-$i'] = {
        'id': serverId(1000 + i),
        'client_habit_id': 'seed-$i',
        'archived_at': null,
      };
    }
    server.loseResponse = 'habits';
    final h = ProductHarness(server);
    await expectLater(
      h.habits.saveHabit(habitDraft()),
      throwsA(isA<ApiException>()),
    );
    final restarted = ProductHarness(server, credentials: h.credentials);
    await restarted.habits.saveHabit(
      habitDraft(frequency: HabitFrequency.specificDays, days: [2, 5]),
    );
    expect(server.habits, hasLength(101));
    expect(server.habits.values.last['frequency_type'], 'specific_days');
    expect(server.habits.values.last['days_of_week'], [2, 5]);
    expect(
      server.requests.where(
        (r) => r.method == 'POST' && r.url.path.endsWith('/habits'),
      ),
      hasLength(1),
    );
    expect(
      server.requests.any(
        (r) =>
            r.url.path.endsWith('/habits') &&
            r.url.queryParameters['offset'] == '100',
      ),
      isTrue,
    );
  });

  test('habit edits preserve its zone and recorded dates; archive retains completions', () async {
    final server = ProductServer();
    final h = ProductHarness(server);
    await h.habits.saveHabit(
      habitDraft(frequency: HabitFrequency.specificDays, days: [1, 4]),
    );
    final id = server.habits.keys.single;
    server.habits[id]!['time_zone'] = 'Pacific/Auckland';
    final old = DateTime.now().subtract(const Duration(days: 150));
    await h.habits.setCompleted(habitId: id, date: old, completed: true);
    final loaded = (await h.habits.loadHabits()).single;
    expect(loaded.targetPerWeek, 2);
    expect(loaded.completedDates, {habitDay(old)});
    expect(loaded.timeZone, 'Pacific/Auckland');
    await h.habits.saveHabit(
      Habit(
        id: loaded.id,
        title: loaded.title,
        category: loaded.category,
        frequency: HabitFrequency.timesPerWeek,
        targetPerWeek: 3,
        timeZone: loaded.timeZone,
        completedDates: loaded.completedDates,
      ),
    );
    expect(server.habits[id]!['time_zone'], 'Pacific/Auckland');
    expect(server.habits[id]!['days_of_week'], isNull);
    final restarted = ProductHarness(server, credentials: h.credentials);
    expect((await restarted.habits.loadHabits()).single.completedDates, {
      habitDay(old),
    });
    await restarted.habits.archiveHabit(id);
    expect(await restarted.habits.loadHabits(), isEmpty);
    expect(server.completions, hasLength(1));
    expect(server.habits[id]!['is_active'], isFalse);
  });

  test('completion replay after response loss and restart is unique; unmark then mark uses another UUID', () async {
    final server = ProductServer();
    final h = ProductHarness(server);
    await h.habits.saveHabit(habitDraft());
    final id = server.habits.keys.single;
    final day = DateTime.now();
    server.loseResponse = 'completions';
    await expectLater(
      h.habits.setCompleted(habitId: id, date: day, completed: true),
      throwsA(isA<ApiException>()),
    );
    final first = server.completions.values.single['client_completion_id'];
    final restarted = ProductHarness(server, credentials: h.credentials);
    await restarted.habits.setCompleted(
      habitId: id,
      date: day,
      completed: true,
    );
    expect(server.completions, hasLength(1));
    await restarted.habits.setCompleted(
      habitId: id,
      date: day,
      completed: false,
    );
    await restarted.habits.setCompleted(
      habitId: id,
      date: day,
      completed: true,
    );
    expect(server.completions, hasLength(1));
    expect(
      server.completions.values.single['client_completion_id'],
      isNot(first),
    );
  });

  test('archiving a goal keeps task and habit records and prevents a stale edit from reopening it', () async {
    final server = ProductServer();
    final h = ProductHarness(server);
    await h.goals.saveGoal(goalDraft());
    final goal = (await h.goals.loadGoals()).single;
    await h.habits.saveHabit(habitDraft(goalId: goal.id));
    await h.goals.deleteGoal(goal.id);
    expect(await h.goals.loadGoals(), isEmpty);
    expect(await h.goals.loadGoal(goal.id), isNull);
    expect(server.tasks, hasLength(1));
    expect(server.habits.values.single['goal_id'], isNull);
    expect((await h.habits.loadHabits()).single.relatedGoalId, isNull);
    await expectLater(h.goals.saveGoal(goal), throwsA(isA<ApiException>()));
    expect(server.goals[goal.id]!['archived_at'], isNotNull);
  });
}
