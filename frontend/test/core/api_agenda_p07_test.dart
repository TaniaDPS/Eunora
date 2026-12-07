import 'dart:async';
import 'dart:convert';

import 'package:eunora/core/api/api_agenda_store.dart';
import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/agenda/agenda.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eunora/core/calendar_zone.dart';
import 'package:eunora/core/config/app_config.dart';

import 'api_client_test.dart' show MemoryCredentials;
import 'api_product_p06_test.dart' show ProductServer, serverId;

DateTime agendaTestNow() => DateTime.utc(2026, 12, 7, 2, 30);

DateTime agendaTestToday() =>
    CalendarZone.dateAt(agendaTestNow(), AppConfig.timeZone);

class AgendaServer extends ProductServer {
  final agenda = <String, Json>{};
  final receipts = <String, Json>{};
  final agendaRequests = <http.Request>[];
  bool loseCreation = false;
  bool loseApplication = false;
  bool loseRemoval = false;
  int? rejectItemRead;
  bool stale = false;
  int? rejectApply;
  int? rejectDay;
  bool rejectNextCompletion = false;
  Completer<void>? holdDay;
  String? heldDate;
  Json? extraSections;
  int applications = 0;

  Json task(int n) => {
    'id': serverId(200 + n),
    'client_task_id': serverId(300 + n),
    'goal_id': serverId(1),
    'position': n,
    'completed_at': null,
    'archived_at': null,
    'label_kind': 'custom_local',
  };

  Json activity(
    int n, {
    String date = '2030-01-02',
    String? taskId,
    String? start = '09:00:00',
    String? end = '09:30:00',
    String zone = 'America/Santiago',
  }) => {
    'id': serverId(1000 + n),
    'client_agenda_item_id': serverId(2000 + n),
    'source_kind': taskId == null ? 'personal_activity' : 'goal_task',
    'goal_task_id': taskId,
    'scheduled_date': date,
    'time_zone': zone,
    'start_time': start,
    'end_time': end,
    'completed_at': null,
    'archived_at': null,
    if (taskId != null) 'task': tasks[taskId],
  };

  Json habit(int n, {String frequency = 'daily', String? time}) => {
    'id': serverId(400 + n),
    'client_habit_id': serverId(500 + n),
    'frequency_type': frequency,
    'scheduled_time': time,
    'time_zone': 'America/Santiago',
    'is_active': true,
    'goal_id': serverId(1),
    'days_of_week': null,
    'times_per_week': frequency == 'times_per_week' ? 3 : null,
    'archived_at': null,
  };

  Json day(String date, int offset) {
    final rows = agenda.values
        .where(
          (row) => row['scheduled_date'] == date && row['archived_at'] == null,
        )
        .map(
          (row) => {
            ...row,
            if (row['goal_task_id'] != null) 'task': tasks[row['goal_task_id']],
            if (row['goal_task_id'] != null)
              'completed_at': tasks[row['goal_task_id']]!['completed_at'],
          },
        )
        .toList();
    Json projection(Json row) => {
      ...row,
      'completed_on_date': completions.values.any(
        (c) => c['habit_id'] == row['id'] && c['completed_on'] == date,
      ),
      'completed_this_week': completions.values
          .where((c) => c['habit_id'] == row['id'])
          .length,
      'target_this_week': row['times_per_week'] ?? 7,
    };
    final projected = habits.values
        .where((h) => h['is_active'] == true && h['archived_at'] == null)
        .map(projection)
        .toList();
    final sections =
        extraSections ??
        {
          'scheduled_items': rows
              .where((row) => row['start_time'] != null)
              .toList(),
          'unscheduled_items': rows
              .where((row) => row['start_time'] == null)
              .toList(),
          'scheduled_habits': projected
              .where((h) => h['scheduled_time'] != null)
              .toList(),
          'unscheduled_habits': projected
              .where(
                (h) =>
                    h['scheduled_time'] == null &&
                    h['frequency_type'] != 'times_per_week',
              )
              .toList(),
          'flexible_habits': projected
              .where(
                (h) =>
                    h['scheduled_time'] == null &&
                    h['frequency_type'] == 'times_per_week',
              )
              .toList(),
          'unplanned_tasks': tasks.values
              .where(
                (task) =>
                    task['completed_at'] == null &&
                    task['archived_at'] == null &&
                    !agenda.values.any(
                      (row) =>
                          row['archived_at'] == null &&
                          row['goal_task_id'] == task['id'],
                    ),
              )
              .toList(),
        };
    return {
      'date': date,
      'limit': 100,
      'offset': offset,
      'totals': {
        for (final entry in sections.entries)
          entry.key: (entry.value as List).length,
      },
      for (final entry in sections.entries)
        entry.key: (entry.value as List).skip(offset).take(100).toList(),
    };
  }

  @override
  Future<http.Response> send(http.Request request) async {
    final path = request.url.path.replaceFirst('/api/v1/', '');
    if (path == 'habits/daily-summary') {
      return response({'total_habits': 0, 'completed_habits': 0});
    }
    if (RegExp(r'^habits/[^/]+/completions$').hasMatch(path) &&
        request.method == 'POST' &&
        rejectNextCompletion) {
      rejectNextCompletion = false;
      requests.add(request);
      return response({
        'error': {
          'code': 'validation_error',
          'message': "completed_on must not be in the habit's local future",
        },
      }, 422);
    }
    if (RegExp(r'^habits/[^/]+/completions/[^/]+$').hasMatch(path) &&
        request.method == 'GET') {
      requests.add(request);
      return response({}, 405);
    }
    if (!path.startsWith('agenda/')) return super.send(request);
    agendaRequests.add(request);
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    if (path == 'agenda/day') {
      if (rejectDay != null) return response({}, rejectDay!);
      final date = request.url.queryParameters['date']!;
      if (date == heldDate) await holdDay?.future;
      return response(
        day(date, int.parse(request.url.queryParameters['offset']!)),
      );
    }
    if (path == 'agenda/items' && request.method == 'GET') {
      return page(
        agenda.values
            .where(
              (row) =>
                  row['archived_at'] == null &&
                  (request.url.queryParameters['date'] == null ||
                      row['scheduled_date'] ==
                          request.url.queryParameters['date']),
            )
            .map(
              (row) => {
                ...row,
                if (row['goal_task_id'] != null)
                  'task': tasks[row['goal_task_id']],
              },
            ),
        request.url,
      );
    }
    if (path == 'agenda/items' && request.method == 'POST') {
      final existing = agenda.values
          .where(
            (row) =>
                row['client_agenda_item_id'] == body['client_agenda_item_id'],
          )
          .firstOrNull;
      final row =
          existing ??
          {
            ...body,
            'id': serverId(9000 + agenda.length),
            'archived_at': null,
            'completed_at': null,
          };
      agenda[row['id'] as String] = row;
      if (loseCreation) {
        loseCreation = false;
        throw http.ClientException('committed creation response lost');
      }
      return response(row, existing == null ? 201 : 200);
    }
    if (path.endsWith('/replace') && request.method == 'POST') {
      final original = agenda[path.split('/')[2]]!;
      final replay = agenda.values
          .where(
            (row) =>
                row['client_agenda_item_id'] == body['client_agenda_item_id'],
          )
          .firstOrNull;
      if (replay != null) return response(replay);
      if (agenda.values.any(
        (row) =>
            row['archived_at'] == null &&
            row['goal_task_id'] == body['goal_task_id'],
      )) {
        return response({
          'error': {'code': 'conflict', 'message': 'Already planned'},
        }, 409);
      }
      original['archived_at'] = '2030-01-02T12:00:00Z';
      final replacement = <String, dynamic>{
        ...body,
        'id': serverId(9000 + agenda.length),
        'archived_at': null,
        'completed_at': null,
        'updated_at': '2030-01-02T12:00:00Z',
        'task': tasks[body['goal_task_id']],
      }..remove('expected_updated_at');
      agenda[replacement['id'] as String] = replacement;
      if (loseCreation) {
        loseCreation = false;
        throw http.ClientException('committed replacement response lost');
      }
      return response(replacement, 201);
    }
    if (path.startsWith('agenda/items/')) {
      if (request.method == 'GET' && rejectItemRead != null) {
        return response({}, rejectItemRead!);
      }
      final row = agenda[path.split('/').last]!;
      if (request.method == 'PATCH') {
        row.addAll(body);
        if (body.containsKey('is_completed') && row['goal_task_id'] != null) {
          tasks[row['goal_task_id']]!['completed_at'] =
              body['is_completed'] == true ? '2030-01-02T12:00:00Z' : null;
        }
        if (body.containsKey('is_completed')) {
          row['completed_at'] = body['is_completed'] == true
              ? '2030-01-02T12:00:00Z'
              : null;
        }
      }
      if (request.method == 'DELETE') {
        row['archived_at'] = '2030-01-02T12:00:00Z';
        if (loseRemoval) {
          loseRemoval = false;
          throw http.ClientException('committed removal response lost');
        }
        return response(null, 204);
      }
      return response(row);
    }
    if (path == 'agenda/conflicts') {
      return response({'conflicts': [], 'unresolved_habit_ids': []});
    }
    if (path == 'agenda/replanning/preview') {
      return response({
        'status': 'ready',
        'conflicts': [],
        'unresolved_habit_ids': [],
        'proposals': [
          {
            'context': body,
            'issued_at': '2030-01-01T00:00:00Z',
            'expires_at': '2030-01-01T00:15:00Z',
            'preview_token': 'a' * 64,
            'moves': [
              for (final id in body['movable_item_ids'] as List)
                {
                  'agenda_item_id': id,
                  'scheduled_date': body['date'],
                  'time_zone': body['time_zone'],
                  'previous_start_time': agenda[id]!['start_time'],
                  'previous_end_time': agenda[id]!['end_time'],
                  'start_time': '11:00:00',
                  'end_time': '11:30:00',
                },
            ],
          },
        ],
      });
    }
    if (path == 'agenda/replanning/apply') {
      if (rejectApply != null) return response({}, rejectApply!);
      final clientId = body['client_application_id'] as String;
      if (receipts[clientId] != null) return response(receipts[clientId]);
      if (stale) return response({}, 409);
      final proposal = body['proposal'] as Json;
      final moves = (proposal['moves'] as List).cast<Json>();
      for (final move in moves) {
        agenda[move['agenda_item_id']]!.addAll({
          'start_time': move['start_time'],
          'end_time': move['end_time'],
        });
      }
      final receipt = {
        'id': serverId(8000),
        'client_application_id': clientId,
        'changes': moves,
      };
      receipts[clientId] = receipt;
      applications++;
      if (loseApplication) {
        loseApplication = false;
        throw http.ClientException('committed application response lost');
      }
      return response(receipt, 201);
    }
    throw StateError('Unexpected ${request.method} $path');
  }
}

ApiAgendaStore agendaStore(
  AgendaServer server, {
  http.Client? client,
  DateTime Function()? now,
  bool durable = false,
}) {
  final transport = ApiTransport(
    baseUrl: 'http://api/api/v1',
    client: client ?? MockClient(server.send),
  );
  final credentials = MemoryCredentials()
    ..value = jsonEncode({'token': newSessionToken(), 'profile_id': 'owner'});
  final api = ApiClient(transport, AnonymousSessions(transport, credentials));
  final local = LocalContent(api);
  if (durable) DurableOperations(api);
  return ApiAgendaStore(
    api,
    local,
    goals: ApiGoalsRepository(api, local),
    now: now ?? agendaTestNow,
  );
}

Json planningRequest(Iterable<String> ids) => {
  'date': '2030-01-02',
  'time_zone': 'America/Santiago',
  'window_start': '08:00:00',
  'window_end': '20:00:00',
  'movable_item_ids': ids.toList(),
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final day = DateTime(2030, 1, 2);

  test('loads each goal once across task sections and refreshes categories on the next load', () async {
    final server = AgendaServer();
    server.goals[serverId(1)] = {
      'id': serverId(1),
      'client_goal_id': serverId(2),
      'completed_at': null,
      'archived_at': null,
    };
    for (var index = 1; index <= 3; index++) {
      final task = server.task(index);
      server.tasks[task['id'] as String] = task;
      if (index < 3) {
        final row = server.activity(
          index,
          taskId: task['id'] as String,
          start: index == 1 ? '09:00:00' : null,
          end: index == 1 ? '09:30:00' : null,
        );
        server.agenda[row['id'] as String] = row;
      }
    }
    final store = agendaStore(server);
    await store.local.write('goals', serverId(2), {'category': 'work'});
    int reads(String path) => server.requests
        .where((r) => r.method == 'GET' && r.url.path == '/api/v1/$path')
        .length;
    await store.loadDay(day);
    expect(store.items, hasLength(3));
    expect(
      store.items.every((item) => item.kind == AgendaActivityKind.work),
      isTrue,
    );
    expect(reads('goals/${serverId(1)}'), 1);
    expect(reads('goals/${serverId(1)}/tasks'), 1);
    final ids = store.items.map((item) => item.id).toSet();
    await store.local.write('goals', serverId(2), {'category': 'personal'});
    await store.loadDay(day);
    expect(
      store.items.every((item) => item.kind == AgendaActivityKind.personal),
      isTrue,
    );
    expect(store.items.map((item) => item.id).toSet(), ids);
    expect(reads('goals/${serverId(1)}'), 2);
    expect(reads('goals/${serverId(1)}/tasks'), 2);
  });

  for (final status in [404, 503]) {
    test(
      'category lookup $status keeps task fallbacks and is attempted once per goal',
      () async {
        final server = AgendaServer();
        for (var index = 1; index <= 2; index++) {
          final task = server.task(index);
          server.tasks[task['id'] as String] = task;
        }
        var lookups = 0;
        final store = agendaStore(
          server,
          client: MockClient((request) async {
            if (request.method == 'GET' &&
                request.url.path == '/api/v1/goals/${serverId(1)}') {
              lookups++;
              return server.response({}, status);
            }
            return server.send(request);
          }),
        );
        await store.local.write(
          'tasks',
          server.task(1)['client_task_id'] as String,
          {'kind': 'work'},
        );
        await store.loadDay(day);
        expect(lookups, 1);
        expect(store.items, hasLength(2));
        expect(
          store.items
              .firstWhere((item) => item.taskId == server.task(1)['id'])
              .kind,
          AgendaActivityKind.work,
        );
        expect(
          store.items
              .firstWhere((item) => item.taskId == server.task(2)['id'])
              .kind,
          AgendaActivityKind.study,
        );
      },
    );
  }

  test('a concurrent Home read returns its day without replacing or cancelling Agenda state', () async {
    final today = DateUtils.dateOnly(agendaTestToday());
    final tomorrow = today.add(const Duration(days: 1));
    final server = AgendaServer()
      ..holdDay = Completer<void>()
      ..heldDate = localDate(today);
    for (final entry in [(1, today), (2, tomorrow)]) {
      final row = server.activity(entry.$1, date: localDate(entry.$2));
      server.agenda[row['id'] as String] = row;
    }
    final store = agendaStore(server);
    final home = ApiHomeRepository(
      store.api,
      store.local,
      ApiIntentionRepository(store.api, store.local),
      agendaStore: store,
    );
    final pending = home.loadToday();
    await Future<void>.delayed(Duration.zero);
    await store.loadDay(tomorrow);
    final totals = Map<String, int>.of(store.totals);
    var notifications = 0;
    store.addListener(() => notifications++);
    server.holdDay!.complete();
    final dashboard = await pending;
    expect(localDate(dashboard.activities.single.startsAt), localDate(today));
    expect(store.items.single.scheduledDate, tomorrow);
    expect(store.items.single.id, serverId(1002));
    expect(store.totals, totals);
    expect(notifications, 0);
  });

  test('loads all six independently paginated sections with real source IDs and zones', () async {
    final server = AgendaServer();
    final a = server.activity(1);
    final task = server.task(1);
    server.extraSections = {
      'scheduled_items': [for (var i = 0; i < 101; i++) server.activity(i)],
      'unscheduled_items': [
        {...a, 'id': serverId(5000), 'start_time': null, 'end_time': null},
      ],
      'scheduled_habits': [
        {
          ...server.habit(1, time: '10:00:00'),
          'completed_on_date': false,
          'completed_this_week': 2,
          'target_this_week': 7,
        },
      ],
      'unscheduled_habits': [
        {
          ...server.habit(2),
          'completed_on_date': true,
          'completed_this_week': 1,
          'target_this_week': 7,
        },
      ],
      'flexible_habits': [
        {
          ...server.habit(3, frequency: 'times_per_week'),
          'completed_on_date': false,
          'completed_this_week': 4,
          'target_this_week': 3,
        },
      ],
      'unplanned_tasks': [task],
    };
    final store = agendaStore(server);
    await store.local.write('tasks', task['client_task_id'] as String, {
      'title': 'Tarea real',
    });
    await store.loadDay(day);
    expect(store.items, hasLength(106));
    expect(store.totals['scheduled_items'], 101);
    expect(
      store.items.where((item) => item.source == AgendaSource.habit),
      hasLength(3),
    );
    expect(
      store.items.singleWhere((item) => item.taskId == task['id']).title,
      'Tarea real',
    );
    expect(
      store.items.every((item) => item.timeZone == 'America/Santiago'),
      isTrue,
    );
    expect(server.agendaRequests.map((r) => r.url.queryParameters['offset']), [
      '0',
      '100',
    ]);
    expect(
      store.items.singleWhere((i) => i.habitId == serverId(403)).subtitle,
      contains('4/3'),
    );
  });

  test('plans the real task, completes and reopens its origin, and archive returns it to backlog', () async {
    final server = AgendaServer();
    final task = server.task(1);
    server.tasks[task['id'] as String] = task;
    final store = agendaStore(server);
    await store.loadDay(day);
    final backlog = store.items.single;
    await store.update(
      backlog.copyWith(
        time: const TimeOfDay(hour: 9, minute: 0),
        durationMinutes: 30,
      ),
    );
    final post = server.agendaRequests.singleWhere((r) => r.method == 'POST');
    final body = jsonDecode(post.body) as Json;
    expect(body['source_kind'], 'goal_task');
    expect(body['goal_task_id'], task['id']);
    expect(body.containsKey('label_kind'), isFalse);
    expect(body.containsKey('title'), isFalse);
    expect(store.items.single.source, AgendaSource.goalTask);
    await store.toggleCompleted(store.items.single.id);
    expect(task['completed_at'], isNotNull);
    expect(store.items.single.completed, isTrue);
    await store.toggleCompleted(store.items.single.id);
    expect(task['completed_at'], isNull);
    await store.remove(store.items.single.id);
    expect(store.items.single.source, AgendaSource.unplannedTask);
    expect(task['archived_at'], isNull);
    final originalClientId =
        server.agenda.values.single['client_agenda_item_id'];
    await store.update(
      store.items.single.copyWith(
        time: const TimeOfDay(hour: 10, minute: 0),
        durationMinutes: 30,
      ),
    );
    expect(store.items.single.source, AgendaSource.goalTask);
    final active = server.agenda.values.singleWhere(
      (row) => row['archived_at'] == null,
    );
    expect(active['client_agenda_item_id'], isNot(originalClientId));
    expect(server.agenda, hasLength(2));
  });

  test('replacement preserves time and old task, rejects duplicate without blocking', () async {
    final server = AgendaServer();
    final oldTask = server.task(1);
    final newTask = server.task(2);
    server.tasks[oldTask['id'] as String] = oldTask;
    server.tasks[newTask['id'] as String] = newTask;
    final original = server.activity(1, taskId: oldTask['id'] as String)
      ..['updated_at'] = '2030-01-01T00:00:00Z';
    final duplicate = server.activity(2, taskId: newTask['id'] as String);
    server.agenda[original['id'] as String] = original;
    server.agenda[duplicate['id'] as String] = duplicate;
    final store = agendaStore(server, durable: true);
    await store.loadDay(day);
    final existing = store.items.singleWhere(
      (item) => item.id == original['id'],
    );
    final changed = AgendaItem(
      id: existing.id,
      title: 'Otra tarea',
      subtitle: 'Tarea',
      kind: existing.kind,
      source: AgendaSource.goalTask,
      taskId: newTask['id'] as String,
      goalId: existing.goalId,
      scheduledDate: existing.scheduledDate,
      time: existing.time,
      durationMinutes: existing.durationMinutes,
      startTimeValue: existing.startTimeValue,
      endTimeValue: existing.endTimeValue,
      timeZone: existing.timeZone,
    );
    await expectLater(
      store.update(changed),
      throwsA(
        isA<ApiException>().having(
          (e) => e.code,
          'code',
          'agenda_replacement_rejected',
        ),
      ),
    );
    expect(original['archived_at'], isNull);
    expect(store.api.operations!.entries.last['state'], 'cancelled');
    duplicate['archived_at'] = '2030-01-02T11:00:00Z';
    await store.update(changed);
    final active = server.agenda.values.singleWhere(
      (row) => row['archived_at'] == null,
    );
    expect(active['goal_task_id'], newTask['id']);
    expect(active['start_time'], original['start_time']);
    expect(active['end_time'], original['end_time']);
    expect(original['archived_at'], isNotNull);
    expect(oldTask['archived_at'], isNull);
    expect(store.api.operations!.entries.last['state'], 'confirmed');
    expect(
      store.items.any(
        (item) =>
            item.taskId == oldTask['id'] &&
            item.source == AgendaSource.unplannedTask,
      ),
      isTrue,
    );
  });

  test('lost task removal is reconciled before replan; a failed absence check retains the creation key', () async {
    final server = AgendaServer();
    final task = server.task(1);
    server.tasks[task['id'] as String] = task;
    var store = agendaStore(server);
    await store.loadDay(day);
    await store.update(
      store.items.single.copyWith(
        time: const TimeOfDay(hour: 9, minute: 0),
        durationMinutes: 30,
      ),
    );
    server.loseRemoval = true;
    await expectLater(
      store.remove(store.items.single.id),
      throwsA(isA<ApiException>()),
    );
    store = agendaStore(server);
    await store.loadDay(day);
    expect(store.items.single.source, AgendaSource.unplannedTask);
    final key = 'agenda.task:${task['id']}';
    final original = await store.local.read('client_ids', key);
    server.rejectItemRead = 503;
    final next = store.items.single.copyWith(
      time: const TimeOfDay(hour: 10, minute: 0),
      durationMinutes: 30,
    );
    await expectLater(store.update(next), throwsA(isA<ApiException>()));
    expect(await store.local.read('client_ids', key), original);
    server.rejectItemRead = null;
    await store.update(next);
    expect(server.agenda, hasLength(2));
    expect(
      server.agenda.values.where((row) => row['archived_at'] == null),
      hasLength(1),
    );
    expect(store.items.single.source, AgendaSource.goalTask);
  });

  test(
    'future habit is rejected before the durable queue; today still works',
    () async {
      final server = AgendaServer();
      final habit = server.habit(1);
      server.habits[habit['id'] as String] = habit;
      // 00:30 UTC on Dec 5 is still Dec 4 in Santiago.
      final store = agendaStore(
        server,
        now: () => DateTime.utc(2026, 12, 5, 0, 30),
        durable: true,
      );
      expect(store.calendarToday, DateTime(2026, 12, 4));
      await store.loadDay(DateTime(2026, 12, 5));
      await expectLater(
        store.toggleCompleted(store.items.single.id),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'habit_future_date',
          ),
        ),
      );
      expect(store.api.operations!.entries, isEmpty);
      expect(server.completions, isEmpty);
      await store.loadDay(store.calendarToday);
      await store.toggleCompleted(store.items.single.id);
      expect(server.completions.values.single['completed_on'], '2026-12-04');
      expect(store.api.operations!.entries.single['state'], 'confirmed');
      await store.toggleCompleted(store.items.single.id);
      expect(server.completions, isEmpty);
      expect(
        store.api.operations!.entries.map((e) => e['state']),
        everyElement('confirmed'),
      );
      expect(
        server.requests.where(
          (request) =>
              request.method == 'GET' &&
              request.url.path.contains('/completions/'),
        ),
        isEmpty,
      );
    },
  );

  test(
    'a rejected habit completion does not block subsequent writes',
    () async {
      final server = AgendaServer();
      final habit = server.habit(1);
      server.habits[habit['id'] as String] = habit;
      final store = agendaStore(
        server,
        now: () => DateTime.utc(2026, 12, 5, 0, 30),
        durable: true,
      );
      await store.loadDay(store.calendarToday);
      server.rejectNextCompletion = true;
      await expectLater(
        store.toggleCompleted(store.items.single.id),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'habit_future_date',
          ),
        ),
      );
      expect(server.completions, isEmpty);
      expect(store.api.operations!.entries.single['state'], 'cancelled');
      expect(store.api.operations!.entries.single['http_status'], 422);
      await store.add(
        AgendaItem(
          id: 'local-after-rejection',
          title: 'Actividad posterior',
          subtitle: 'Actividad',
          kind: AgendaActivityKind.personal,
          scheduledDate: store.calendarToday,
        ),
      );
      expect(server.agenda, hasLength(1));
      expect(store.api.operations!.entries.last['state'], 'confirmed');
      final projectedHabit = store.items.singleWhere((i) => i.habitId != null);
      await store.toggleCompleted(projectedHabit.id);
      expect(server.completions.values.single['completed_on'], '2026-12-04');
      expect(store.api.operations!.entries.last['state'], 'confirmed');
      expect(
        store.items.singleWhere((i) => i.habitId != null).completed,
        isTrue,
      );
    },
  );

  test('habit completion uses the selected local date and survives recreation without a copied activity', () async {
    final server = AgendaServer();
    final habit = server.habit(1);
    server.habits[habit['id'] as String] = habit;
    DateTime now() => DateTime.utc(2030, 1, 2, 15);
    var store = agendaStore(server, now: now);
    await store.loadDay(day);
    await store.toggleCompleted(store.items.single.id);
    expect(server.completions.values.single['completed_on'], '2030-01-02');
    store = agendaStore(server, now: now);
    await store.loadDay(day);
    expect(store.items.single.completed, isTrue);
    await store.toggleCompleted(store.items.single.id);
    expect(server.completions, isEmpty);
    expect(server.agenda, isEmpty);
  });

  test(
    'AGE03 schedules the existing habit and preserves its completion',
    () async {
      final server = AgendaServer();
      final habit = server.habit(1, frequency: 'times_per_week');
      server.habits[habit['id'] as String] = habit;
      final store = agendaStore(
        server,
        now: () => DateTime.utc(2030, 1, 2, 15),
      );
      await store.loadDay(day);
      final originalId = store.items.single.id;
      await store.toggleCompleted(originalId);
      final originalCompletion = Map.of(server.completions.values.single);
      await store.update(
        store.items.single.copyWith(
          time: const TimeOfDay(hour: 18, minute: 30),
        ),
      );
      expect(server.habits, hasLength(1));
      expect(server.agenda, isEmpty);
      expect(habit['scheduled_time'], '18:30:00');
      expect(habit['frequency_type'], 'times_per_week');
      expect(habit['times_per_week'], 3);
      expect(habit['goal_id'], serverId(1));
      expect(server.completions.values.single, originalCompletion);
      expect(store.items.single.id, originalId);
      expect(store.items.single.completed, isTrue);
      expect(store.items.single.time, const TimeOfDay(hour: 18, minute: 30));
      expect(store.items.single.subtitle, isNot(contains('America/Santiago')));
    },
  );

  test('AGE02 retains a personal activity duration after reload', () async {
    final server = AgendaServer();
    final store = agendaStore(server);
    await store.loadDay(day);
    await store.add(
      AgendaItem(
        id: 'custom-duration',
        title: 'Lectura',
        subtitle: '75 min',
        kind: AgendaActivityKind.personal,
        durationMinutes: 75,
        scheduledDate: day,
      ),
    );
    await store.loadDay(day);
    final item = store.items.single;
    expect(item.durationMinutes, 75);
    expect(item.time, isNull);
    await store.update(
      item.copyWith(time: const TimeOfDay(hour: 9, minute: 0)),
    );
    await store.loadDay(day);
    expect(store.items.single.id, item.id);
    expect(store.items.single.durationMinutes, 75);
    expect(server.agenda.values.single['end_time'], '10:15:00');
  });

  test('AGE02 preserves custom duration of an unscheduled task', () async {
    final server = AgendaServer();
    final task = server.task(1);
    server.tasks[task['id'] as String] = task;
    final store = agendaStore(server);
    await store.loadDay(day);
    await store.update(store.items.single.copyWith(durationMinutes: 75));
    expect(store.items.single.durationMinutes, 75);
    expect(store.items.single.time, isNull);
    final plannedId = store.items.single.id;
    await store.update(
      store.items.single.copyWith(time: const TimeOfDay(hour: 9, minute: 0)),
    );
    expect(server.agenda, hasLength(1));
    expect(store.items.single.id, plannedId);
    expect(store.items.single.durationMinutes, 75);
    expect(server.agenda.values.single['end_time'], '10:15:00');
  });

  test(
    'editing preserves zone, seconds, and independently changed completion',
    () async {
      final server = AgendaServer();
      final row = server.activity(
        1,
        start: '09:00:35.123456',
        end: '09:30:35.123456',
        zone: 'Europe/Madrid',
      );
      server.agenda[row['id'] as String] = row;
      final store = agendaStore(server);
      await store.loadDay(day);
      final staleItem = store.items.single;
      row['completed_at'] = '2030-01-02T10:00:00Z';
      await store.update(staleItem.copyWith(title: 'Renombrada'));
      final patch = jsonDecode(
        server.agendaRequests.lastWhere((r) => r.method == 'PATCH').body,
      ) as Json;
      expect(patch['start_time'], '09:00:35.123456');
      expect(patch['end_time'], '09:30:35.123456');
      expect(patch['time_zone'], 'Europe/Madrid');
      expect(patch.containsKey('is_completed'), isFalse);
      expect(store.items.single.completed, isTrue);
      await store.update(store.items.single.copyWith(clearTime: true));
      expect(row['start_time'], isNull);
      expect(row['end_time'], isNull);
    },
  );

  test('lost creation response reconciles stable UUID before saving a changed schedule', () async {
    final server = AgendaServer()..loseCreation = true;
    final store = agendaStore(server);
    await store.loadDay(day);
    final item = AgendaItem(
      id: 'draft',
      title: 'Leer',
      subtitle: '30 min',
      kind: AgendaActivityKind.personal,
      scheduledDate: day,
      time: const TimeOfDay(hour: 9, minute: 0),
      durationMinutes: 30,
    );
    await expectLater(store.add(item), throwsA(isA<ApiException>()));
    await store.add(item.copyWith(time: const TimeOfDay(hour: 10, minute: 0)));
    expect(server.agenda, hasLength(1));
    expect(
      server.agendaRequests.where(
        (r) => r.method == 'POST' && r.url.path.endsWith('/items'),
      ),
      hasLength(1),
    );
    expect(store.items.single.time, const TimeOfDay(hour: 10, minute: 0));
  });

  test('preview does not mutate; apply sends exact signed moves, and lost receipt replays once after recreation', () async {
    final server = AgendaServer();
    for (var i = 1; i <= 2; i++) {
      final row = server.activity(i);
      server.agenda[row['id'] as String] = row;
    }
    var store = agendaStore(server);
    await store.loadDay(day);
    final preview = await store.preview(planningRequest(server.agenda.keys));
    expect(
      server.agenda.values.every((row) => row['start_time'] == '09:00:00'),
      isTrue,
    );
    final proposal = (preview['proposals'] as List).first as Json;
    server.loseApplication = true;
    await expectLater(
      store.applyProposal(proposal),
      throwsA(isA<ApiException>()),
    );
    expect(server.applications, 1);
    expect(await store.pendingApplication(), isNotEmpty);
    await expectLater(
      store.preview(planningRequest(server.agenda.keys)),
      throwsA(isA<ApiException>()),
    );
    store = agendaStore(server);
    server.stale = true; // Receipt replay succeeds even after the original proposal is stale.
    await store.recoverApplication();
    expect(server.applications, 1);
    final applies = server.agendaRequests
        .where((r) => r.url.path.endsWith('/apply'))
        .toList();
    expect(applies, hasLength(2));
    expect(applies[0].body, applies[1].body);
    expect((jsonDecode(applies.first.body) as Json)['proposal'], proposal);
    expect(await store.pendingApplication(), isEmpty);
  });

  for (final status in [429, 500, 503]) {
    test(
      'apply $status retains the durable request and makes no false success',
      () async {
        final server = AgendaServer()..rejectApply = status;
        final row = server.activity(1);
        server.agenda[row['id'] as String] = row;
        final store = agendaStore(server);
        final proposal =
            ((await store.preview(
                          planningRequest(server.agenda.keys),
                        ))['proposals']
                        as List)
                    .first
                as Json;
        await expectLater(
          store.applyProposal(proposal),
          throwsA(isA<ApiException>()),
        );
        expect(await store.pendingApplication(), isNotEmpty);
        expect(server.applications, 0);
        server.rejectApply = null;
        await store.recoverApplication();
        expect(server.applications, 1);
      },
    );
  }

  test(
    'stale preview remains unapplied and requires a new explicit preview',
    () async {
      final server = AgendaServer()..stale = true;
      final row = server.activity(1);
      server.agenda[row['id'] as String] = row;
      final store = agendaStore(server);
      final proposal =
          ((await store.preview(
                        planningRequest(server.agenda.keys),
                      ))['proposals']
                      as List)
                  .first
              as Json;
      await expectLater(
        store.applyProposal(proposal),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
      );
      expect(await store.pendingApplication(), isEmpty);
      expect(row['start_time'], '09:00:00');
      expect(server.applications, 0);
    },
  );

  test(
    'Home includes every page and the original task label and state',
    () async {
      final server = AgendaServer();
      final today = localDate(agendaTestToday());
      for (var i = 0; i < 101; i++) {
        final row = server.activity(i, date: today);
        server.agenda[row['id'] as String] = row;
      }
      final task = server.task(1)..['completed_at'] = '2030-01-02T12:00:00Z';
      server.tasks[task['id'] as String] = task;
      final row = server.activity(
        102,
        date: today,
        taskId: task['id'] as String,
      );
      server.agenda[row['id'] as String] = row;
      final tomorrow = server.activity(103, date: '2035-01-01');
      server.agenda[tomorrow['id'] as String] = tomorrow;
      final store = agendaStore(server);
      await store.local.write('tasks', task['client_task_id'] as String, {
        'title': 'Nombre original de tarea',
      });
      final home = ApiHomeRepository(
        store.api,
        store.local,
        ApiIntentionRepository(store.api, store.local),
        agendaStore: store,
      );
      final dashboard = await home.loadToday();
      expect(dashboard.activities, hasLength(102));
      expect(
        dashboard.activities.singleWhere((item) => item.id == row['id']).title,
        'Nombre original de tarea',
      );
      expect(
        dashboard.activities
            .singleWhere((item) => item.id == row['id'])
            .completed,
        isTrue,
      );
      await home.setActivityCompleted(
        activityId: row['id'] as String,
        completed: false,
      );
      expect(task['completed_at'], isNull);
      expect(
        (await home.loadToday()).activities
            .singleWhere((item) => item.id == row['id'])
            .completed,
        isFalse,
      );
    },
  );

  test(
    'a late day response cannot replace a more recently selected date',
    () async {
      final server = AgendaServer()
        ..holdDay = Completer<void>()
        ..heldDate = '2030-01-02';
      for (var i = 2; i <= 3; i++) {
        final row = server.activity(i, date: '2030-01-0$i');
        server.agenda[row['id'] as String] = row;
      }
      final store = agendaStore(server);
      final first = store.loadDay(day);
      await Future<void>.delayed(Duration.zero);
      await store.loadDay(DateTime(2030, 1, 3));
      server.holdDay!.complete();
      await first;
      expect(store.items.single.scheduledDate, DateTime(2030, 1, 3));
    },
  );
}
