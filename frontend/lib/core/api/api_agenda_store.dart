import 'product_operation_payloads.dart';

import 'package:flutter/material.dart';

import '../../features/agenda/agenda.dart';
import '../../features/goals/domain/goals_data.dart';
import '../../features/habits/domain/habit_repository.dart';
import '../config/app_config.dart';
import 'api_client.dart';
import 'api_repositories.dart';
import 'local_content.dart';

class ApiAgendaStore extends AgendaSessionStore {
  ApiAgendaStore(
    this.api,
    this.local, {
    GoalsRepository? goals,
    HabitRepository? habits,
  }) : goals = goals ?? ApiGoalsRepository(api, local),
       habits = habits ?? ApiHabitRepository(api, local),
       super(seedDemo: false) {
    api.operations?.register('agenda.add', (p) => add(agendaFromPayload(p)));
    api.operations?.register(
      'agenda.update',
      (p) => update(agendaFromPayload(p)),
    );
    api.operations?.register('agenda.remove', (p) async {
      final item = agendaFromPayload(p);
      items.removeWhere((i) => i.id == item.id);
      items.add(item);
      await remove(item.id);
    });
    api.operations?.register('agenda.toggle', (p) async {
      final item = agendaFromPayload(p);
      items.removeWhere((i) => i.id == item.id);
      items.add(item);
      await toggleCompleted(item.id);
    });
    api.operations?.register('agenda.apply', (p) async {
      if ((await pendingApplication()).isNotEmpty) {
        await recoverApplication();
      } else {
        await applyProposal(p);
      }
    });
  }
  final ApiClient api;
  final LocalContent local;
  final GoalsRepository goals;
  final HabitRepository habits;
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  int _loading = 0;
  Map<String, int> totals = {};
  @override
  void forgetLocalState() {
    _loading++;
    totals = {};
    super.forgetLocalState();
  }

  @override
  bool get supportsLocalReplanning => false;
  @override
  bool get usesServerData => true;

  static TimeOfDay? timeOf(String? value) {
    if (value == null) return null;
    final parts = value.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  static String timeValue(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}:00';

  Future<AgendaItem> _task(
    Json row,
    DateTime day, {
    required Map<String, GoalCategory?> goalCategories,
    Json? planning,
  }) async {
    final goalId = row['goal_id'] as String;
    if (!goalCategories.containsKey(goalId)) {
      try {
        goalCategories[goalId] = (await goals.loadGoal(goalId))?.category;
      } on SessionRecoveryException {
        rethrow;
      } on ApiException catch (error) {
        if (error.status == 401 || error.status == 403) rethrow;
        // La categoría es opcional; conservar el respaldo de la etiqueta.
        goalCategories[goalId] = null;
      }
    }
    final text = await local.readLabel(
      'tasks',
      row['client_task_id'] as String,
      row,
    );
    final start = planning?['start_time'] as String?;
    final end = planning?['end_time'] as String?;
    return AgendaItem(
      id: planning?['id'] as String? ?? 'task:${row['id']}',
      title: text['title'] as String? ?? 'Tarea sin texto local',
      subtitle:
          'Tarea de objetivo${planning == null ? ' · Sin planificar' : ''} · ${planning?['time_zone'] ?? AppConfig.timeZone}',
      kind: AgendaActivityKind.values.firstWhere(
        (v) => v.name == (goalCategories[goalId]?.name ?? text['kind']),
        orElse: () => AgendaActivityKind.study,
      ),
      source: planning == null
          ? AgendaSource.unplannedTask
          : AgendaSource.goalTask,
      taskId: row['id'] as String,
      goalId: row['goal_id'] as String,
      time: timeOf(start),
      startTimeValue: start,
      endTimeValue: end,
      timeZone: planning?['time_zone'] as String? ?? AppConfig.timeZone,
      durationMinutes: _duration(start, end),
      completed: row['completed_at'] != null,
      scheduledDate: day,
    );
  }

  static int? _duration(String? start, String? end) {
    if (start == null || end == null) return null;
    final a = timeOf(start)!;
    final b = timeOf(end)!;
    return b.hour * 60 + b.minute - a.hour * 60 - a.minute;
  }

  Future<AgendaItem> _item(
    Json row,
    DateTime day,
    Map<String, GoalCategory?> goalCategories,
  ) async {
    if (row['source_kind'] == 'goal_task') {
      return _task(
        row['task'] as Json,
        day,
        goalCategories: goalCategories,
        planning: row,
      );
    }
    final label = await local.readLabel(
      'agenda',
      row['client_agenda_item_id'] as String,
      row,
    );
    final start = row['start_time'] as String?;
    final end = row['end_time'] as String?;
    return AgendaItem(
      id: row['id'] as String,
      title: label['title'] as String? ?? 'Actividad sin texto local',
      subtitle: '${label['subtitle'] ?? 'Actividad'} · ${row['time_zone']}',
      kind: AgendaActivityKind.values.firstWhere(
        (v) => v.name == label['kind'],
        orElse: () => AgendaActivityKind.personal,
      ),
      time: timeOf(start),
      completed: row['completed_at'] != null,
      scheduledDate: day,
      durationMinutes:
          _duration(start, end) ?? label['duration_minutes'] as int?,
      goalId: label['goal_id'] as String?,
      timeZone: row['time_zone'] as String,
      startTimeValue: start,
      endTimeValue: end,
    );
  }

  Future<AgendaItem> _habit(Json row, DateTime day) async {
    final label = await local.readLabel(
      'habits',
      row['client_habit_id'] as String,
      row,
    );
    final flexible = row['frequency_type'] == 'times_per_week';
    return AgendaItem(
      id: 'habit:${row['id']}:${localDate(day)}',
      title: label['title'] as String? ?? 'Hábito sin texto local',
      subtitle:
          'Hábito${flexible ? ' flexible' : ''} · ${row['completed_this_week']}/${row['target_this_week']} esta semana · ${row['time_zone']}',
      kind: AgendaActivityKind.wellbeing,
      source: AgendaSource.habit,
      habitId: row['id'] as String,
      goalId: row['goal_id'] as String?,
      time: timeOf(row['scheduled_time'] as String?),
      startTimeValue: row['scheduled_time'] as String?,
      timeZone: row['time_zone'] as String,
      scheduledDate: day,
      completed: row['completed_on_date'] as bool,
    );
  }

  @override
  Future<void> load() => loadDay(_day);

  @override
  Future<void> loadDay(DateTime day) async {
    _day = DateUtils.dateOnly(day);
    final generation = ++_loading;
    final projection = await readDay(day);
    if (generation != _loading) return;
    items
      ..clear()
      ..addAll(projection.items);
    totals = projection.totals;
    api.productChanged(notifyListeners);
  }

  /// Lee la proyección sin cambiar el día ni los datos visibles de Agenda.
  Future<({List<AgendaItem> items, Map<String, int> totals})> readDay(
    DateTime day,
  ) async {
    day = DateUtils.dateOnly(day);
    final loaded = <AgendaItem>[];
    final goalCategories = <String, GoalCategory?>{};
    var offset = 0;
    var counts = <String, int>{};
    while (true) {
      final page = await api.request(
        'GET',
        'agenda/day?date=${localDate(day)}&limit=100&offset=$offset',
      ) as Json;
      counts = (page['totals'] as Json).map(
        (key, value) => MapEntry(key, value as int),
      );
      for (final section in ['scheduled_items', 'unscheduled_items']) {
        for (final row in (page[section] as List).cast<Json>()) {
          loaded.add(await _item(row, day, goalCategories));
        }
      }
      for (final section in [
        'scheduled_habits',
        'unscheduled_habits',
        'flexible_habits',
      ]) {
        for (final row in (page[section] as List).cast<Json>()) {
          loaded.add(await _habit(row, day));
        }
      }
      for (final row in (page['unplanned_tasks'] as List).cast<Json>()) {
        loaded.add(await _task(row, day, goalCategories: goalCategories));
      }
      offset += 100;
      if (counts.values.every((total) => total <= offset)) break;
    }
    final unique = {for (final item in loaded) item.id: item};
    return (items: unique.values.toList(), totals: counts);
  }

  Json _schedule(AgendaItem item) {
    final time = item.time;
    final unchanged = time != null && time == timeOf(item.startTimeValue);
    final sameDuration =
        item.durationMinutes ==
        _duration(item.startTimeValue, item.endTimeValue);
    final start = time == null
        ? null
        : unchanged
        ? item.startTimeValue
        : timeValue(time);
    final endMinutes = time == null
        ? 0
        : time.hour * 60 + time.minute + (item.durationMinutes ?? 30);
    if (time != null &&
        (!unchanged || !sameDuration || item.endTimeValue == null) &&
        (endMinutes >= 1440 || endMinutes <= time.hour * 60 + time.minute)) {
      throw const ApiException(
        422,
        'La actividad debe tener una duración positiva y terminar antes de medianoche.',
      );
    }
    return {
      'scheduled_date': localDate(item.scheduledDate ?? _day),
      'time_zone': item.timeZone ?? AppConfig.timeZone,
      'start_time': start,
      'end_time': time == null
          ? null
          : unchanged && sameDuration && item.endTimeValue != null
          ? item.endTimeValue
          : timeValue(
              TimeOfDay(hour: endMinutes ~/ 60, minute: endMinutes % 60),
            ),
    };
  }

  Future<void> _saveLabel(String clientId, AgendaItem item) =>
      local.write('agenda', clientId, {
        'title': item.title,
        'subtitle': item.durationMinutes == null
            ? 'Actividad'
            : '${item.durationMinutes} min',
        'kind': item.kind.name,
        'duration_minutes': item.durationMinutes,
        'goal_id': item.goalId,
      });

  @override
  Future<void> add(AgendaItem item) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('agenda.add', agendaPayload(item, _day));
      return;
    }
    if (item.taskId != null) {
      await _reconcileTaskRemoval(item.taskId!);
    }
    final clientId = await local.clientId(
      'agenda',
      item.taskId == null ? item.id : 'task:${item.taskId}',
    );
    final schedule = _schedule(item);
    if (item.source == AgendaSource.habit) {
      throw const ApiException(
        422,
        'Edita el horario del hábito desde Mis hábitos.',
      );
    }
    if (item.taskId == null) await _saveLabel(clientId, item);
    final existing = (await api.list('agenda/items'))
        .where((row) => row['client_agenda_item_id'] == clientId)
        .firstOrNull;
    if (existing != null && existing['goal_task_id'] != item.taskId) {
      throw const ApiException(
        409,
        'El inicio anterior ya planificó otra tarea. Vuelve a la agenda antes de crear una nueva planificación.',
      );
    }
    final saved =
        existing ??
        await api.request(
          'POST',
          'agenda/items',
          body: {
            ...schedule,
            'client_agenda_item_id': clientId,
            'source_kind': item.taskId == null
                ? 'personal_activity'
                : 'goal_task',
            if (item.taskId != null) 'goal_task_id': item.taskId,
            if (item.taskId == null) 'label_kind': 'custom_local',
          },
        ) as Json;
    if (saved['archived_at'] != null) {
      throw const ApiException(
        409,
        'Esta planificación fue archivada. Vuelve a cargar la agenda.',
      );
    }
    if (existing != null) {
      await api.request('PATCH', 'agenda/items/${saved['id']}', body: schedule);
    }
    await load();
  }

  @override
  Future<void> update(AgendaItem updated) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('agenda.update', agendaPayload(updated, _day));
      return;
    }
    final item = updated;
    if (item.source == AgendaSource.unplannedTask) return add(item);
    if (item.source == AgendaSource.habit) {
      throw const ApiException(
        422,
        'Edita el horario del hábito desde Mis hábitos.',
      );
    }
    final row = await api.request('GET', 'agenda/items/${item.id}') as Json;
    if (row['goal_task_id'] != item.taskId) {
      throw const ApiException(
        409,
        'La tarea de origen no se puede cambiar desde una planificación existente.',
      );
    }
    if (row['archived_at'] != null) {
      throw const ApiException(409, 'Esta planificación está archivada.');
    }
    final schedule = _schedule(item);
    if (item.source == AgendaSource.activity) {
      await _saveLabel(row['client_agenda_item_id'] as String, item);
    }
    await api.request('PATCH', 'agenda/items/${item.id}', body: schedule);
    await load();
  }

  @override
  Future<void> remove(String id) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run(
        'agenda.remove',
        agendaPayload(items.firstWhere((i) => i.id == id), _day),
      );
      return;
    }
    final item = items.firstWhere((i) => i.id == id);
    if (item.source == AgendaSource.habit ||
        item.source == AgendaSource.unplannedTask) {
      throw const ApiException(
        422,
        'Este elemento se administra desde su origen.',
      );
    }
    if (item.taskId != null) {
      await local.write('agenda_task_removals', item.taskId!, {
        'planning_id': id,
      });
    }
    await api.request('DELETE', 'agenda/items/$id');
    if (item.taskId != null) {
      await _reconcileTaskRemoval(item.taskId!);
    }
    await load();
  }

  Future<void> _reconcileTaskRemoval(String taskId) async {
    final pending = await local.read('agenda_task_removals', taskId);
    if (pending.isEmpty) return;
    final removed = await api.request(
      'GET',
      'agenda/items/${pending['planning_id']}',
    ) as Json;
    if (removed['archived_at'] == null) {
      throw const ApiException(
        409,
        'La planificación anterior sigue activa. Actualiza la agenda antes de volver a planificar.',
      );
    }
    final key = 'agenda.task:$taskId';
    final current = await local.read('client_ids', key);
    if (current['id'] == removed['client_agenda_item_id']) {
      await local.write('client_ids', key, {'id': newClientId()});
    }
    await local.write('agenda_task_removals', taskId, {});
  }

  @override
  Future<void> toggleCompleted(String id) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run(
        'agenda.toggle',
        agendaPayload(items.firstWhere((i) => i.id == id), _day),
      );
      return;
    }
    final item = items.firstWhere((i) => i.id == id);
    if (item.habitId != null) {
      await habits.setCompleted(
        habitId: item.habitId!,
        date: item.scheduledDate!,
        completed: !item.completed,
      );
    } else if (item.taskId != null) {
      await goals.setTaskCompleted(item.goalId!, item.taskId!, !item.completed);
    } else {
      await api.request(
        'PATCH',
        'agenda/items/$id',
        body: {'is_completed': !item.completed},
      );
    }
    await load();
  }

  Future<Json> conflicts(DateTime day, String zone) async => await api.request(
    'GET',
    'agenda/conflicts?date=${localDate(day)}&time_zone=${Uri.encodeQueryComponent(zone)}',
  ) as Json;

  Future<Json> preview(Json request) async {
    if ((await pendingApplication()).isNotEmpty) {
      throw const ApiException(
        409,
        'Primero recupera la aplicación pendiente.',
      );
    }
    return await api.request('POST', 'agenda/replanning/preview', body: request)
        as Json;
  }

  Future<Json> pendingApplication() =>
      local.read('agenda_replanning', 'pending');

  Future<void> applyProposal(Json proposal) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('agenda.apply', proposal);
      return;
    }
    final pending = await pendingApplication();
    if (pending.isNotEmpty) {
      throw const ApiException(
        409,
        'Primero recupera la aplicación pendiente.',
      );
    }
    await local.write('agenda_replanning', 'pending', {
      'client_application_id': newClientId(),
      'proposal': proposal,
    });
    await recoverApplication();
  }

  Future<void> recoverApplication() async {
    final payload = await pendingApplication();
    if (payload.isEmpty) return;
    try {
      await api.request('POST', 'agenda/replanning/apply', body: payload);
    } on ApiException catch (error) {
      if ([400, 403, 404, 409, 422].contains(error.status)) {
        await local.write('agenda_replanning', 'pending', {});
      }
      rethrow;
    }
    await local.write('agenda_replanning', 'pending', {});
    try {
      await load();
    } catch (_) {
      throw const ApiException(
        null,
        'El servidor confirmó los cambios, pero no pudimos actualizar la agenda. Vuelve a cargar el día.',
      );
    }
  }
}
