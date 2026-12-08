import 'product_operation_payloads.dart';

import 'package:flutter/material.dart';

import '../../features/agenda/agenda.dart';
import '../../features/goals/domain/goals_data.dart';
import '../../features/habits/domain/habit_repository.dart';
import '../config/app_config.dart';
import '../calendar_zone.dart';
import 'api_client.dart';
import 'api_repositories.dart';
import 'local_content.dart';

String _agendaCategoryToApi(AgendaActivityKind kind) => kind.name;

AgendaActivityKind _agendaCategoryFromApi(
  Object? value,
  AgendaActivityKind fallback,
) => AgendaActivityKind.values.firstWhere(
  (kind) => kind.name == value,
  orElse: () => fallback,
);

class ApiAgendaStore extends AgendaSessionStore {
  ApiAgendaStore(
    this.api,
    this.local, {
    GoalsRepository? goals,
    HabitRepository? habits,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       goals = goals ?? ApiGoalsRepository(api, local),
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
  final DateTime Function() _now;
  Future<bool> _registeredAccount() async {
    await api.sessions.connect();
    return api.sessions.accountEmail != null;
  }

  @override
  DateTime get calendarToday => CalendarZone.dateAt(_now(), AppConfig.timeZone);
  late DateTime _day = calendarToday;

  /// Validate before enqueueing. A future habit completion is rejected by
  /// the server and must not block unrelated durable operations.
  void validateHabitCompletion(AgendaItem item) {
    if (item.habitId == null || item.completed) return;
    final date = item.scheduledDate ?? _day;
    final today = CalendarZone.dateAt(
      _now(),
      item.timeZone ?? AppConfig.timeZone,
    );
    if (DateUtils.dateOnly(date).isAfter(today)) {
      throw const ApiException(
        422,
        'Todavía no puedes completar un hábito de un día futuro.',
        code: 'habit_future_date',
      );
    }
  }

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

  Future<EunoraGoal?> _relatedGoal(
    String goalId,
    Map<String, EunoraGoal?> cache,
  ) async {
    if (!cache.containsKey(goalId)) {
      try {
        cache[goalId] = await goals.loadGoal(goalId);
      } on SessionRecoveryException {
        rethrow;
      } on ApiException catch (error) {
        if (error.status == 401 || error.status == 403) rethrow;
        cache[goalId] = null;
      }
    }
    return cache[goalId];
  }

  Future<AgendaItem> _task(
    Json row,
    DateTime day, {
    required Map<String, EunoraGoal?> relatedGoals,
    Json? planning,
  }) async {
    final goalId = row['goal_id'] as String;
    final goal = await _relatedGoal(goalId, relatedGoals);
    final text = await local.readLabel(
      'tasks',
      row['client_task_id'] as String,
      row,
    );
    final start = planning?['start_time'] as String?;
    final end = planning?['end_time'] as String?;
    final clientId = planning?['client_agenda_item_id'] as String?;
    final duration =
        _duration(start, end) ??
        (clientId == null
            ? null
            : (await local.read('agenda', clientId))['duration_minutes']
                  as int?);
    return AgendaItem(
      id: planning?['id'] as String? ?? 'task:${row['id']}',
      title: (row['title'] as String?)?.trim().isNotEmpty == true
          ? (row['title'] as String).trim()
          : text['title'] as String? ?? 'Tarea sin texto local',
      subtitle:
          'Tarea${duration == null ? '' : ' · $duration min'}'
          ' · Objetivo: ${goal?.title ?? 'No disponible'}',
      kind: AgendaActivityKind.values.firstWhere(
        (v) => v.name == (goal?.category.name ?? text['kind']),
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
      durationMinutes: duration,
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
    Map<String, EunoraGoal?> relatedGoals,
  ) async {
    if (row['source_kind'] == 'goal_task') {
      return _task(
        row['task'] as Json,
        day,
        relatedGoals: relatedGoals,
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
    final goalId = row['goal_id'] as String? ?? label['goal_id'] as String?;
    final goal = goalId == null
        ? null
        : await _relatedGoal(goalId, relatedGoals);
    final duration =
        _duration(start, end) ??
        row['estimated_duration_minutes'] as int? ??
        label['duration_minutes'] as int?;
    final remoteTitle = (row['title'] as String?)?.trim();
    return AgendaItem(
      id: row['id'] as String,
      title: remoteTitle?.isNotEmpty == true
          ? remoteTitle!
          : label['title'] as String? ?? 'Actividad sin texto local',
      subtitle:
          'Actividad${duration == null ? '' : ' · $duration min'}'
          '${goalId == null ? '' : ' · Objetivo: ${goal?.title ?? 'No disponible'}'}',
      kind: _agendaCategoryFromApi(
        row['category'] ?? label['kind'],
        AgendaActivityKind.personal,
      ),
      time: timeOf(start),
      completed: row['completed_at'] != null,
      scheduledDate: day,
      durationMinutes: duration,
      goalId: goalId,
      timeZone: row['time_zone'] as String,
      startTimeValue: start,
      endTimeValue: end,
    );
  }

  Future<AgendaItem> _habit(
    Json row,
    DateTime day,
    Map<String, EunoraGoal?> relatedGoals,
  ) async {
    final label = await local.readLabel(
      'habits',
      row['client_habit_id'] as String,
      row,
    );
    final serverTitle = row['title'] as String?;
    final flexible = row['frequency_type'] == 'times_per_week';
    final goalId = row['goal_id'] as String?;
    final goal = goalId == null
        ? null
        : await _relatedGoal(goalId, relatedGoals);
    return AgendaItem(
      id: 'habit:${row['id']}:${localDate(day)}',
      title: serverTitle?.trim().isNotEmpty == true
          ? serverTitle!.trim()
          : label['title'] as String? ?? 'Hábito sin texto local',
      subtitle:
          'Hábito${flexible ? ' flexible' : ''} · ${row['completed_this_week']}/${row['target_this_week']} esta semana'
          '${goalId == null ? '' : ' · Objetivo: ${goal?.title ?? 'No disponible'}'}',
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
    final relatedGoals = <String, EunoraGoal?>{};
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
          loaded.add(await _item(row, day, relatedGoals));
        }
      }
      for (final section in [
        'scheduled_habits',
        'unscheduled_habits',
        'flexible_habits',
      ]) {
        for (final row in (page[section] as List).cast<Json>()) {
          loaded.add(await _habit(row, day, relatedGoals));
        }
      }
      for (final row in (page['unplanned_tasks'] as List).cast<Json>()) {
        loaded.add(await _task(row, day, relatedGoals: relatedGoals));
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
    if (item.taskId == null) {
      await _saveLabel(clientId, item);
    } else {
      await local.write('agenda', clientId, {
        'duration_minutes': item.durationMinutes,
      });
    }
    final existing = (await api.list('agenda/items'))
        .where((row) => row['client_agenda_item_id'] == clientId)
        .firstOrNull;
    if (existing != null && existing['goal_task_id'] != item.taskId) {
      throw const ApiException(
        409,
        'El inicio anterior ya planificó otra tarea. Vuelve a la agenda antes de crear una nueva planificación.',
      );
    }
    final registered = await _registeredAccount();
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
            if (item.taskId == null) ...{
              'label_kind': 'custom_local',
              if (registered) ...{
                'title': item.title,
                'category': _agendaCategoryToApi(item.kind),
                'goal_id': item.goalId,
                if (item.time == null && item.durationMinutes != null)
                  'estimated_duration_minutes': item.durationMinutes,
              },
            },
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
      if (registered) {
        final missing = <String, dynamic>{};
        if (saved['title'] == null && item.title.trim().isNotEmpty) {
          missing['title'] = item.title;
        }
        if (saved['category'] == null) {
          missing['category'] = _agendaCategoryToApi(item.kind);
        }
        if (saved['goal_id'] == null && item.goalId != null) {
          missing['goal_id'] = item.goalId;
        }
        if (saved['estimated_duration_minutes'] == null &&
            item.time == null &&
            item.durationMinutes != null) {
          missing['estimated_duration_minutes'] = item.durationMinutes;
        }
        if (missing.isNotEmpty) {
          await api.request(
            'PATCH',
            'agenda/items/${saved['id']}',
            body: {'content_if_missing': missing},
          );
        }
      }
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
      final habitId = item.habitId;
      final time = item.time;
      if (habitId == null || time == null) {
        throw const ApiException(422, 'Elige un horario para el hábito.');
      }
      // Modificar únicamente el horario recurrente; no tocar frecuencia,
      // objetivo, etiquetas ni registros de cumplimiento.
      await api.request(
        'PATCH',
        'habits/$habitId',
        body: {'scheduled_time': timeValue(time)},
      );
      await load();
      return;
    }
    final row = await api.request('GET', 'agenda/items/${item.id}') as Json;
    if (row['goal_task_id'] != item.taskId) {
      if (row['goal_task_id'] == null || item.taskId == null) {
        throw const ApiException(
          409,
          'Elige una tarea de otro objetivo o del objetivo actual.',
        );
      }
      await _replaceTaskPlanning(row, item);
      return;
    }
    if (row['archived_at'] != null) {
      throw const ApiException(409, 'Esta planificación está archivada.');
    }
    final schedule = _schedule(item);
    final clientId = row['client_agenda_item_id'] as String;
    final registered = await _registeredAccount();
    if (item.source == AgendaSource.activity) {
      await _saveLabel(clientId, item);
    } else {
      await local.write('agenda', clientId, {
        'duration_minutes': item.durationMinutes,
      });
    }
    await api.request('PATCH', 'agenda/items/${item.id}', body: schedule);
    if (registered && item.source == AgendaSource.activity) {
      final missing = <String, dynamic>{};
      if (row['title'] == null && item.title.trim().isNotEmpty) {
        missing['title'] = item.title;
      }
      if (row['category'] == null) {
        missing['category'] = _agendaCategoryToApi(item.kind);
      }
      if (row['goal_id'] == null && item.goalId != null) {
        missing['goal_id'] = item.goalId;
      }
      if (row['estimated_duration_minutes'] == null &&
          item.time == null &&
          item.durationMinutes != null) {
        missing['estimated_duration_minutes'] = item.durationMinutes;
      }
      if (missing.isNotEmpty) {
        await api.request(
          'PATCH',
          'agenda/items/${item.id}',
          body: {'content_if_missing': missing},
        );
      }
    }
    await load();
  }

  Future<void> _replaceTaskPlanning(Json original, AgendaItem item) async {
    final oldTask = original['goal_task_id'] as String;
    final newTask = item.taskId!;
    // Freeze a distinct UUID per replacement; the server replays it safely.
    final clientId = await local.clientId(
      'agenda_replacement',
      '${item.id}:$newTask',
    );
    final saved = await api.request(
      'POST',
      'agenda/items/${item.id}/replace',
      body: {
        ..._schedule(item),
        'position': original['position'] ?? 0,
        'source_kind': 'goal_task',
        'goal_task_id': newTask,
        'client_agenda_item_id': clientId,
        'expected_updated_at': original['updated_at'],
      },
    ) as Json;
    final savedClientId = saved['client_agenda_item_id'] as String;
    await local.write('agenda', savedClientId, {
      'duration_minutes': item.durationMinutes,
    });
    await local.write('client_ids', 'agenda.task:$newTask', {
      'id': savedClientId,
    });
    final oldKey = 'agenda.task:$oldTask';
    final oldMapping = await local.read('client_ids', oldKey);
    if (oldMapping['id'] == original['client_agenda_item_id']) {
      await local.write('client_ids', oldKey, {'id': newClientId()});
    }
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
    // Do not reinterpret a replayed intent or change its date.
    if (api.operations?.executing != true) {
      validateHabitCompletion(items.firstWhere((i) => i.id == id));
    }
    final item = items.firstWhere((i) => i.id == id);
    if (api.operations != null && !api.operations!.executing) {
      if (item.habitId != null) {
        // Use the same durable intent as Mis hábitos and Inicio. The agenda
        // refresh is not part of the saved write's HTTP checkpoint sequence.
        await habits.setCompleted(
          habitId: item.habitId!,
          date: item.scheduledDate ?? _day,
          completed: !item.completed,
        );
        await load();
      } else {
        await api.operations!.run('agenda.toggle', agendaPayload(item, _day));
      }
      return;
    }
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
