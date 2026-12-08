import 'product_operation_payloads.dart';
import '../../features/goals/domain/goals_data.dart';
import '../../features/messages_interventions/domain/messages_interventions.dart';
import '../../features/messages_interventions/domain/context_support.dart';
import '../../features/habits/domain/habit.dart';
import '../../features/habits/domain/habit_repository.dart';
import '../../features/home/domain/home_dashboard.dart';
import '../../features/home/domain/home_repository.dart';
import 'api_agenda_store.dart';
import '../../features/agenda/domain/agenda_item.dart';
import '../../features/intentions/domain/intention_repository.dart';
import '../../features/intentions/domain/intention_catalog.dart';
import '../config/app_config.dart';
import '../calendar_zone.dart';
import 'api_client.dart';
import 'api_interventions.dart';
import 'api_focus_sessions.dart';
import 'local_content.dart';

bool _hasUsableSyncedTitle(String value, String fallback) {
  final title = value.trim();
  return title.isNotEmpty && title != fallback;
}

String? _syncedString(Object? value) {
  final text = value as String?;
  return text?.trim().isEmpty == true ? null : text?.trim();
}

Json? _goalTimeframe(EunoraGoal goal) {
  final mode = goal.duration.name;
  if (mode == GoalDuration.date.name && goal.deadline != null) {
    return {'mode': mode, 'date': localDate(goal.deadline!)};
  }
  if (mode == GoalDuration.date.name) return null;
  return {'mode': mode};
}

String _categoryToApi(String value) => switch (value.trim()) {
  'Bienestar' => 'wellbeing',
  'Estudio' => 'study',
  'Personal' => 'personal',
  'Trabajo' => 'work',
  'Otro' => 'other',
  _ => value.trim().toLowerCase(),
};

String _categoryFromApi(Object? value, String fallback) => switch (value) {
  'wellbeing' => 'Bienestar',
  'study' => 'Estudio',
  'personal' => 'Personal',
  'work' => 'Trabajo',
  'other' => 'Otro',
  String text when text.trim().isNotEmpty => text,
  _ => fallback,
};

class ApiHabitRepository implements HabitRepository {
  ApiHabitRepository(this.api, this.local) {
    api.operations?.register(
      'habit.save',
      (p) => saveHabit(habitFromPayload(p)),
    );
    api.operations?.register(
      'habit.archive',
      (p) => archiveHabit(p['id'] as String),
    );
    api.operations?.register(
      'habit.active',
      (p) => setActive(habitId: p['id'] as String, active: p['active'] as bool),
    );
    api.operations?.register(
      'habit.complete',
      (p) => setCompleted(
        habitId: p['id'] as String,
        date: DateTime.parse(p['date'] as String),
        completed: p['completed'] as bool,
      ),
    );
  }
  final ApiClient api;
  final LocalContent local;
  Future<bool> _registeredAccount() async {
    await api.sessions.connect();
    return api.sessions.accountEmail != null;
  }

  static const _frequencies = {
    HabitFrequency.daily: 'daily',
    HabitFrequency.specificDays: 'specific_days',
    HabitFrequency.timesPerWeek: 'times_per_week',
  };

  @override
  Future<List<Habit>> loadHabits() async {
    final result = <Habit>[];
    final instant = DateTime.now();
    for (final row in await api.list('habits')) {
      final today = CalendarZone.dateAt(
        instant,
        row['time_zone'] as String? ?? AppConfig.timeZone,
      );
      final from = DateTime.utc(
        today.year,
        today.month,
        today.day,
      ).subtract(const Duration(days: 365));
      final id = row['id'] as String;
      final label = await local.readLabel(
        'habits',
        row['client_habit_id'] as String,
        row,
      );
      final serverTitle = row['title'] as String?;
      final history = await api.list(
        'habits/$id/completions?from=${localDate(from)}&to=${localDate(today)}',
      );
      result.add(
        Habit(
          id: id,
          title: serverTitle?.trim().isNotEmpty == true
              ? serverTitle!.trim()
              : label['title'] as String? ?? 'Hábito sin texto local',
          category: _categoryFromApi(
            row['category'],
            label['category'] as String? ?? 'Otro',
          ),
          frequency: _frequencies.entries
              .firstWhere((e) => e.value == row['frequency_type'])
              .key,
          targetPerWeek: row['frequency_type'] == 'specific_days'
              ? (row['days_of_week'] as List).length
              : row['times_per_week'] as int? ?? 7,
          scheduledDays: (row['days_of_week'] as List? ?? []).cast<int>(),
          scheduledTime: row['scheduled_time'] as String?,
          timeZone: row['time_zone'] as String?,
          relatedGoalId: row['goal_id'] as String?,
          active: row['is_active'] as bool,
          agendaLinked: label['agenda_linked'] as bool? ?? false,
          completedDates: history
              .map((e) => habitDay(DateTime.parse(e['completed_on'] as String)))
              .toSet(),
        ),
      );
    }
    return result;
  }

  @override
  Future<void> saveHabit(Habit habit) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('habit.save', habitPayload(habit));
      return;
    }
    final registered = await _registeredAccount();
    var existing = isServerId(habit.id)
        ? await api.request('GET', 'habits/${habit.id}') as Json
        : null;
    final clientId =
        existing?['client_habit_id'] as String? ??
        await local.clientId('habits', habit.id);
    existing ??= (await api.list('habits'))
        .where((h) => h['client_habit_id'] == clientId)
        .firstOrNull;
    if (existing?['archived_at'] != null) {
      throw const ApiException(409, 'El hábito está archivado.');
    }
    await local.write('habits', clientId, {
      'title': habit.title,
      'category': habit.category,
      'agenda_linked': habit.agendaLinked,
    });
    final body = <String, dynamic>{
      'label_kind': 'custom_local',
      'label_key': null,
      if (registered && existing == null) ...{
        'title': habit.title,
        'category': _categoryToApi(habit.category),
      },
      'goal_id': habit.relatedGoalId,
      'frequency_type': _frequencies[habit.frequency],
      'days_of_week': habit.frequency == HabitFrequency.specificDays
          ? habit.scheduledDays
          : null,
      'times_per_week': habit.frequency == HabitFrequency.timesPerWeek
          ? habit.targetPerWeek
          : null,
      'scheduled_time': habit.scheduledTime,
      'time_zone':
          habit.timeZone ?? existing?['time_zone'] ?? AppConfig.timeZone,
      'is_active': habit.active,
    };
    if (existing == null) body['client_habit_id'] = clientId;
    final saved = await api.request(
      existing == null ? 'POST' : 'PATCH',
      existing == null ? 'habits' : 'habits/${existing['id']}',
      body: body,
    ) as Json;
    if (registered && existing != null) {
      final missing = <String, dynamic>{};
      if (existing['title'] == null &&
          _hasUsableSyncedTitle(habit.title, 'Hábito sin texto local')) {
        missing['title'] = habit.title;
      }
      if (existing['category'] == null && habit.category.trim().isNotEmpty) {
        missing['category'] = _categoryToApi(habit.category);
      }
      if (missing.isNotEmpty) {
        await api.request(
          'PATCH',
          'habits/${existing['id']}',
          body: {'content_if_missing': missing},
        );
      }
    }
    if (saved['archived_at'] != null) {
      throw const ApiException(409, 'El hábito está archivado.');
    }
  }

  @override
  Future<void> archiveHabit(String habitId) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('habit.archive', {'id': habitId});
      return;
    }
    await api.request('DELETE', 'habits/$habitId');
  }

  @override
  Future<void> setActive({
    required String habitId,
    required bool active,
  }) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('habit.active', {
        'id': habitId,
        'active': active,
      });
      return;
    }
    await api.request('PATCH', 'habits/$habitId', body: {'is_active': active});
  }

  @override
  Future<void> setCompleted({
    required String habitId,
    required DateTime date,
    required bool completed,
  }) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('habit.complete', {
        'id': habitId,
        'date': date.toIso8601String(),
        'completed': completed,
      });
      return;
    }
    final day = localDate(date);
    if (completed) {
      await api.request(
        'POST',
        'habits/$habitId/completions',
        body: {
          'client_completion_id': await local.clientId(
            'completions',
            '$habitId.$day',
          ),
          'completed_on': day,
        },
      );
    } else {
      await api.request('DELETE', 'habits/$habitId/completions/$day');
      // A later completion is a new operation, not a replay of a deleted row.
      await local.write('client_ids', 'completions.$habitId.$day', {
        'id': newClientId(),
      });
    }
  }
}

class ApiGoalsRepository extends GoalsRepository {
  ApiGoalsRepository(this.api, this.local) {
    api.operations?.register('goal.save', (p) => saveGoal(goalFromPayload(p)));
    api.operations?.register(
      'goal.delete',
      (p) => deleteGoal(p['id'] as String),
    );
    api.operations?.register(
      'goal.complete',
      (p) => setGoalCompleted(p['id'] as String, p['completed'] as bool),
    );
    api.operations?.register(
      'task.complete',
      (p) => setTaskCompleted(
        p['goal'] as String,
        p['id'] as String,
        p['completed'] as bool,
      ),
    );
  }
  final ApiClient api;
  final LocalContent local;
  Future<bool> _registeredAccount() async {
    await api.sessions.connect();
    return api.sessions.accountEmail != null;
  }

  Future<EunoraGoal> _goal(Json row) async {
    final id = row['id'] as String;
    final label = await local.readLabel(
      'goals',
      row['client_goal_id'] as String,
      row,
    );
    final serverTitle = row['title'] as String?;
    final timeframe = row['timeframe'] as Json?;
    final durationName =
        timeframe?['mode'] as String? ?? label['duration'] as String?;
    final steps = <GoalStep>[];
    for (final task in await api.list('goals/$id/tasks')) {
      final text = await local.readLabel(
        'tasks',
        task['client_task_id'] as String,
        task,
      );
      steps.add(
        GoalStep(
          id: task['id'] as String,
          title:
              _syncedString(task['title']) ??
              text['title'] as String? ??
              'Tarea sin texto local',
          completed: task['completed_at'] != null,
        ),
      );
    }
    return EunoraGoal(
      id: id,
      title: serverTitle?.trim().isNotEmpty == true
          ? serverTitle!.trim()
          : label['title'] as String? ?? 'Objetivo sin texto local',
      category: GoalCategory.values.firstWhere(
        (v) => v.name == (row['category'] ?? label['category']),
        orElse: () => GoalCategory.other,
      ),
      duration: GoalDuration.values.firstWhere(
        (v) => v.name == durationName,
        orElse: () => GoalDuration.noDate,
      ),
      steps: steps,
      deadline: DateTime.tryParse(
        (timeframe?['date'] as String?) ?? label['deadline'] as String? ?? '',
      ),
      supportMessage: label['support_message'] as String?,
      supportMessageId: label['support_message_id'] as String?,
      completed: row['completed_at'] != null,
    );
  }

  @override
  Future<List<EunoraGoal>> loadGoals() async =>
      Future.wait((await api.list('goals')).map(_goal));

  @override
  Future<int> countActiveGoals() async =>
      (await api.list('goals?state=active')).length;

  @override
  Future<EunoraGoal?> loadGoal(String id) async {
    try {
      final row = await api.request('GET', 'goals/$id') as Json;
      if (row['archived_at'] != null) return null;
      return await _goal(row);
    } on ApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  @override
  Future<void> saveGoal(EunoraGoal goal) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('goal.save', goalPayload(goal));
      return;
    }
    final registered = await _registeredAccount();
    final existing = isServerId(goal.id)
        ? await api.request('GET', 'goals/${goal.id}') as Json
        : null;
    final clientId =
        existing?['client_goal_id'] as String? ??
        await local.clientId('goals', goal.id);
    await local.write('goals', clientId, {
      'title': goal.title,
      'category': goal.category.name,
      'duration': goal.duration.name,
      'deadline': goal.deadline?.toIso8601String(),
      'support_message': goal.supportMessage,
      'support_message_id': goal.supportMessageId,
    });
    final row =
        existing ??
        await api.request(
          'POST',
          'goals',
          body: {
            'client_goal_id': clientId,
            'label_kind': 'custom_local',
            if (registered) ...{
              'title': goal.title,
              'category': goal.category.name,
              'timeframe': ?_goalTimeframe(goal),
            },
          },
        ) as Json;
    if (registered && existing != null) {
      final missing = <String, dynamic>{};
      if (existing['title'] == null &&
          _hasUsableSyncedTitle(goal.title, 'Objetivo sin texto local')) {
        missing['title'] = goal.title;
      }
      if (existing['category'] == null) {
        missing['category'] = goal.category.name;
      }
      if (existing['timeframe'] == null) {
        final timeframe = _goalTimeframe(goal);
        if (timeframe != null) missing['timeframe'] = timeframe;
      }
      if (missing.isNotEmpty) {
        await api.request(
          'PATCH',
          'goals/${existing['id']}',
          body: {'content_if_missing': missing},
        );
      }
    }
    if (row['archived_at'] != null) {
      throw const ApiException(409, 'El objetivo está archivado.');
    }
    final id = row['id'] as String;
    final previousTasks = await api.list('goals/$id/tasks');
    final retainedIds = <String>{};
    for (var index = 0; index < goal.steps.length; index++) {
      final step = goal.steps[index];
      var previous = previousTasks.where((t) => t['id'] == step.id).firstOrNull;
      if (previous == null && isServerId(step.id)) {
        throw const ApiException(
          409,
          'Una tarea ya no está disponible. Vuelve a cargar el objetivo.',
        );
      }
      final stepClientId =
          previous?['client_task_id'] as String? ??
          await local.clientId('tasks', '$id.${step.id}');
      previous ??= previousTasks
          .where((t) => t['client_task_id'] == stepClientId)
          .firstOrNull;
      await local.write('tasks', stepClientId, {'title': step.title});
      final taskContent = <String, dynamic>{
        if (registered && previous?['title'] == null) 'title': step.title,
      };
      final task =
          previous ??
          await api.request(
            'POST',
            'goals/$id/tasks',
            body: {
              'client_task_id': stepClientId,
              'label_kind': 'custom_local',
              'position': index,
              if (registered) 'title': step.title,
            },
          ) as Json;
      if (registered && previous != null && taskContent.isNotEmpty) {
        await api.request(
          'PATCH',
          'goals/$id/tasks/${task['id']}',
          body: {'content_if_missing': taskContent},
        );
      }
      retainedIds.add(task['id'] as String);
      final patch = <String, dynamic>{
        if ((task['completed_at'] != null) != step.completed)
          'is_completed': step.completed,
        if (task['position'] != index) 'position': index,
      };
      if (patch.isNotEmpty) {
        await api.request(
          'PATCH',
          'goals/$id/tasks/${task['id']}',
          body: patch,
        );
      }
    }
    for (final task in previousTasks) {
      if (!retainedIds.contains(task['id'])) {
        await api.request('DELETE', 'goals/$id/tasks/${task['id']}');
      }
    }
    if ((row['completed_at'] != null) != goal.completed) {
      await api.request(
        'PATCH',
        'goals/$id',
        body: {'is_completed': goal.completed},
      );
    }
    api.productChanged(notifyListeners);
  }

  @override
  Future<void> setGoalCompleted(String goalId, bool completed) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('goal.complete', {
        'id': goalId,
        'completed': completed,
      });
      return;
    }
    await api.request(
      'PATCH',
      'goals/$goalId',
      body: {'is_completed': completed},
    );
    api.productChanged(notifyListeners);
  }

  @override
  Future<void> deleteGoal(String id) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('goal.delete', {'id': id});
      return;
    }
    await api.request('DELETE', 'goals/$id');
    api.productChanged(notifyListeners);
  }

  @override
  Future<void> setTaskCompleted(
    String goalId,
    String stepId,
    bool completed,
  ) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('task.complete', {
        'goal': goalId,
        'id': stepId,
        'completed': completed,
      });
      return;
    }
    await api.request(
      'PATCH',
      'goals/$goalId/tasks/$stepId',
      body: {'is_completed': completed},
    );
    api.productChanged(notifyListeners);
  }
}

class ApiIntentionRepository implements IntentionRepository {
  ApiIntentionRepository(this.api, this.local) {
    api.operations?.register(
      'intention.save',
      (p) => _saveSelection(
        selectionFromPayload(p),
        p['statement_key'] as String?,
      ),
    );
  }
  final ApiClient api;
  final LocalContent local;
  static const areas = intentionApiAreas;

  @override
  Future<IntentionSelection?> loadSelection() async {
    try {
      final row =
          await api.request('GET', 'guiding-intentions/current') as Json;
      final categoryId =
          areas.entries.where((e) => e.value == row['area']).firstOrNull?.key ??
          'redes';
      final preset = row['statement_kind'] == 'preset'
          ? intentionPresetTitle(categoryId, row['statement_key'] as String?)
          : null;
      // Known catalog statements need no device-local label or extra request.
      final label = preset == null
          ? await local.readLabel(
              'intentions',
              row['client_guiding_intention_id'] as String,
              row,
            )
          : {'title': preset};
      return IntentionSelection(
        resourceId: row['id'] as String,
        categoryId: categoryId,
        title: (label['title'] as String?)?.trim().isNotEmpty == true
            ? label['title'] as String
            : null,
      );
    } on ApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  @override
  Future<void> saveSelection(IntentionSelection selection) async {
    if (selection.title == null || selection.title!.trim().isEmpty) {
      throw StateError('Elige una intención antes de guardar.');
    }
    final key = intentionPresetKey(selection.categoryId, selection.title);
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('intention.save', {
        ...selectionPayload(selection),
        'statement_key': ?key,
      });
      return;
    }
    await _saveSelection(selection, key);
  }

  Future<void> _saveSelection(IntentionSelection selection, String? key) async {
    if (selection.title == null || selection.title!.trim().isEmpty) {
      throw StateError('Elige una intención antes de guardar.');
    }
    final clientId = await local.clientId(
      'intentions',
      '${selection.categoryId}.${selection.title}',
    );
    await local.write('intentions', clientId, {'title': selection.title});
    String frequency;
    try {
      final current =
          await api.request('GET', 'guiding-intentions/current') as Json;
      frequency = current['suggestion_frequency'] as String;
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
      frequency =
          (await local.read('settings', 'onboarding'))['frequency']
              as String? ??
          'balanced';
    }
    final preferences = await api.request(
      'GET',
      'profiles/me/intervention-preferences',
    ) as Json;

    frequency = switch (preferences['max_per_24_hours']) {
      4 => 'frequent',
      2 => 'balanced',
      1 => 'calm',
      _ => frequency,
    };
    await api.request(
      'POST',
      'guiding-intentions',
      body: {
        'client_guiding_intention_id': clientId,
        'area': areas[selection.categoryId],
        'statement_kind': key == null ? 'custom_local' : 'preset',
        'statement_key': ?key,
        'suggestion_frequency': frequency,
      },
    );
    // A later selection, even of the same phrase, is a new activation.
    await local.write(
      'client_ids',
      'intentions.${selection.categoryId}.${selection.title}',
      {'id': newClientId()},
    );
  }
}

class ApiHomeRepository implements HomeRepository {
  ApiHomeRepository(
    this.api,
    this.local,
    this.intentions, {
    required this.agendaStore,
    this.focusSessions,
  });
  final ApiClient api;
  final LocalContent local;
  final ApiIntentionRepository intentions;
  final ApiAgendaStore agendaStore;
  final ApiFocusSessions? focusSessions;
  @override
  Future<HomeDashboard> loadToday() async {
    final now = agendaStore.calendarToday;
    final projection = await agendaStore.readDay(now);
    final habits = await api.request(
      'GET',
      'habits/daily-summary?date=${localDate(now)}',
    ) as Json;
    final activities = <AgendaActivity>[
      for (final item in projection.items)
        if (item.source != AgendaSource.unplannedTask &&
            item.scheduledDate?.year == now.year &&
            item.scheduledDate?.month == now.month &&
            item.scheduledDate?.day == now.day)
          AgendaActivity(
            id: item.id,
            startsAt: DateTime(
              now.year,
              now.month,
              now.day,
              item.time?.hour ?? 23,
              item.time?.minute ?? 59,
            ),
            title: item.title,
            category: item.source == AgendaSource.habit
                ? AgendaCategory.habits
                : switch (item.kind) {
                    AgendaActivityKind.personal => AgendaCategory.personal,
                    AgendaActivityKind.study => AgendaCategory.study,
                    AgendaActivityKind.wellbeing => AgendaCategory.wellbeing,
                    AgendaActivityKind.work => AgendaCategory.work,
                    AgendaActivityKind.other => AgendaCategory.other,
                  },
            completed: item.completed,
            hasFixedTime: item.time != null,
            isAgendaItem: item.source != AgendaSource.habit,
          ),
    ];
    final selection = await intentions.loadSelection();
    Duration? focusDuration;
    if (focusSessions != null) {
      await focusSessions!.restore();
      if (!focusSessions!.pending && focusSessions!.error == null) {
        final sessions = await api.list('focus-sessions');
        if (sessions.every((s) => s['effective_duration_seconds'] is int)) {
          focusDuration = Duration(
            seconds: sessions.fold<int>(
              0,
              (sum, s) => sum + (s['effective_duration_seconds'] as int),
            ),
          );
        }
      }
    }
    return HomeDashboard(
      date: now,
      activities: activities,
      currentIntention: selection?.toActiveIntention(),
      metrics: HomeMetrics(
        focusDuration: focusDuration,
        completedHabits: habits['completed_habits'] as int,
        totalHabits: habits['total_habits'] as int,
      ),
    );
  }

  @override
  Future<void> setActivityCompleted({
    required String activityId,
    required bool completed,
  }) async {
    if (activityId.startsWith('habit:')) {
      final projection = await agendaStore.readDay(agendaStore.calendarToday);
      final item = projection.items.firstWhere((item) => item.id == activityId);
      if (item.completed != completed) {
        if (completed) agendaStore.validateHabitCompletion(item);
        await agendaStore.habits.setCompleted(
          habitId: item.habitId!,
          date: item.scheduledDate!,
          completed: completed,
        );
      }
      return;
    }
    await api.request(
      'PATCH',
      'agenda/items/$activityId',
      body: {'is_completed': completed},
    );
  }
}

class ApiMessagesRepository extends MessagesInterventionsRepository {
  ApiMessagesRepository(this.api, this.local, {this.contextSupport})
    : interventions = ApiInterventions(api) {
    api.operations?.register(
      'message.save',
      (p) => saveMessage(messageFromPayload(p)),
    );
    api.operations?.register(
      'message.delete',
      (p) => deleteMessage(p['id'] as String),
    );
    api.operations?.register(
      'message.active',
      (p) => setMessageActive(
        messageId: p['id'] as String,
        active: p['active'] as bool,
      ),
    );
  }
  final ApiClient api;
  final LocalContent local;
  final ApiInterventions interventions;
  @override
  final ContextSupportRepository? contextSupport;
  @override
  bool get usesServerInterventions => true;
  static const triggers = {
    EunoraMessageTrigger.home: 'start',
    EunoraMessageTrigger.intentionDrift: 'intention_deviation',
    EunoraMessageTrigger.intervention: 'intervention',
  };

  @override
  Future<List<EunoraMessage>> loadMessages() async {
    final result = <EunoraMessage>[];
    for (final row in await api.list('personal-messages')) {
      result.add(
        EunoraMessage(
          id: row['id'] as String,
          text: row['content'] as String,
          triggers: triggers.entries
              .where((e) => (row['triggers'] as List).contains(e.value))
              .map((e) => e.key)
              .toSet(),
          active: row['active'] as bool,
          intentionId: row['intention_id'] as String?,
          goalId: row['goal_id'] as String?,
        ),
      );
    }
    return result;
  }

  @override
  Future<void> saveMessage(EunoraMessage message) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('message.save', messagePayload(message));
      return;
    }
    final existing = isServerId(message.id);
    await api.request(
      existing ? 'PATCH' : 'POST',
      existing ? 'personal-messages/${message.id}' : 'personal-messages',
      body: {
        if (!existing && api.operations != null)
          'client_message_id': await local.clientId('messages', message.id),
        'content': message.text,
        'triggers': message.triggers.map((t) => triggers[t]).toList(),
        'active': message.active,
        'intention_id': message.intentionId,
        'goal_id': message.goalId,
      },
    );
    api.productChanged(() => contextSupport?.refresh());
    api.productChanged(notifyListeners);
  }

  @override
  Future<void> deleteMessage(String messageId) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('message.delete', {'id': messageId});
      return;
    }
    await api.request('DELETE', 'personal-messages/$messageId');
    api.productChanged(() => contextSupport?.refresh());
    api.productChanged(notifyListeners);
  }

  @override
  Future<void> setMessageActive({
    required String messageId,
    required bool active,
  }) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('message.active', {
        'id': messageId,
        'active': active,
      });
      return;
    }
    await api.request(
      'PATCH',
      'personal-messages/$messageId',
      body: {'active': active},
    );
    api.productChanged(() => contextSupport?.refresh());
    api.productChanged(notifyListeners);
  }

  @override
  Future<List<EunoraIntervention>> loadInterventions() => interventions.list();

  @override
  Future<List<EunoraIntervention>> loadDeliverableInterventions() =>
      interventions.list(deliverable: true);

  @override
  Future<EunoraIntervention?> loadDeliverableIntervention(String id) =>
      interventions.deliverableDetail(id);

  @override
  Future<EunoraIntervention> loadIntervention(String id) =>
      interventions.detail(id);

  @override
  Future<bool> hasPendingInterventionAction(String id) =>
      interventions.pending(id);

  @override
  Future<bool> canDiscardRejectedResponse(String id) =>
      interventions.canDiscardRejected(id);

  @override
  Future<void> discardRejectedResponse(String id) async {
    try {
      await interventions.discardRejected(id);
    } finally {
      api.productChanged(notifyListeners);
    }
  }

  @override
  Future<void> retryInterventionAction(String id) async {
    try {
      await interventions.retry(id);
    } finally {
      api.productChanged(notifyListeners);
    }
  }

  @override
  Future<void> saveInterventionFeedback(
    String id,
    String rating,
    bool falsePositive,
  ) async {
    try {
      await interventions.feedback(id, rating, falsePositive);
    } finally {
      api.productChanged(notifyListeners);
    }
  }

  @override
  Future<void> updateIntervention(EunoraIntervention intervention) async {
    try {
      await interventions.respond(intervention);
    } finally {
      api.productChanged(notifyListeners);
    }
  }
}
