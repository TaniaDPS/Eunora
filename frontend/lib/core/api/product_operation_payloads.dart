import 'package:flutter/material.dart' show TimeOfDay;

import '../../features/agenda/domain/agenda_item.dart';
import 'api_client.dart';
import '../../features/goals/domain/goals_data.dart';
import '../../features/habits/domain/habit.dart';
import '../../features/messages_interventions/domain/messages_interventions.dart';
import '../../features/intentions/domain/intention_repository.dart';

// These are local intents, including private labels. Only repository-built
// request bodies cross the network; this payload is never sent as an API body.
Json goalPayload(EunoraGoal g) => {
  'id': g.id,
  'title': g.title,
  'category': g.category.name,
  'duration': g.duration.name,
  'deadline': g.deadline?.toIso8601String(),
  'support_message': g.supportMessage,
  'support_message_id': g.supportMessageId,
  'completed': g.completed,
  'steps': [
    for (final s in g.steps)
      {'id': s.id, 'title': s.title, 'completed': s.completed},
  ],
};
EunoraGoal goalFromPayload(Json p) => EunoraGoal(
  id: p['id'] as String,
  title: p['title'] as String,
  category: GoalCategory.values.byName(p['category'] as String),
  duration: GoalDuration.values.byName(p['duration'] as String),
  deadline: DateTime.tryParse(p['deadline'] as String? ?? ''),
  supportMessage: p['support_message'] as String?,
  supportMessageId: p['support_message_id'] as String?,
  completed: p['completed'] as bool,
  steps: [
    for (final s in (p['steps'] as List).cast<Json>())
      GoalStep(
        id: s['id'] as String,
        title: s['title'] as String,
        completed: s['completed'] as bool,
      ),
  ],
);
Json habitPayload(Habit h) => {
  'id': h.id,
  'title': h.title,
  'category': h.category,
  'frequency': h.frequency.name,
  'target': h.targetPerWeek,
  'days': h.scheduledDays,
  'time': h.scheduledTime,
  'zone': h.timeZone,
  'goal': h.relatedGoalId,
  'linked': h.agendaLinked,
  'active': h.active,
};
Habit habitFromPayload(Json p) => Habit(
  id: p['id'] as String,
  title: p['title'] as String,
  category: p['category'] as String,
  frequency: HabitFrequency.values.byName(p['frequency'] as String),
  targetPerWeek: p['target'] as int,
  scheduledDays: (p['days'] as List).cast<int>(),
  scheduledTime: p['time'] as String?,
  timeZone: p['zone'] as String?,
  relatedGoalId: p['goal'] as String?,
  agendaLinked: p['linked'] as bool,
  active: p['active'] as bool,
);
Json messagePayload(EunoraMessage m) => {
  'id': m.id,
  'text': m.text,
  'triggers': m.triggers.map((t) => t.name).toList(),
  'active': m.active,
  'intention': m.intentionId,
  'goal': m.goalId,
};
EunoraMessage messageFromPayload(Json p) => EunoraMessage(
  id: p['id'] as String,
  text: p['text'] as String,
  triggers: (p['triggers'] as List)
      .map((v) => EunoraMessageTrigger.values.byName(v as String))
      .toSet(),
  active: p['active'] as bool,
  intentionId: p['intention'] as String?,
  goalId: p['goal'] as String?,
);
Json selectionPayload(IntentionSelection s) => {
  'category': s.categoryId,
  'title': s.title,
  'id': s.resourceId,
};
IntentionSelection selectionFromPayload(Json p) => IntentionSelection(
  categoryId: p['category'] as String,
  title: p['title'] as String,
  resourceId: p['id'] as String?,
);

Json agendaPayload(AgendaItem item, DateTime day) => {
  'id': item.id,
  'title': item.title,
  'subtitle': item.subtitle,
  'kind': item.kind.name,
  'source': item.source.name,
  'date': (item.scheduledDate ?? day).toIso8601String(),
  'hour': item.time?.hour,
  'minute': item.time?.minute,
  'completed': item.completed,
  'duration': item.durationMinutes,
  'goal': item.goalId,
  'task': item.taskId,
  'habit': item.habitId,
  'zone': item.timeZone,
  'start': item.startTimeValue,
  'end': item.endTimeValue,
};
AgendaItem agendaFromPayload(Json p) => AgendaItem(
  id: p['id'] as String,
  title: p['title'] as String,
  subtitle: p['subtitle'] as String,
  kind: AgendaActivityKind.values.byName(p['kind'] as String),
  source: AgendaSource.values.byName(p['source'] as String),
  scheduledDate: DateTime.parse(p['date'] as String),
  time: p['hour'] == null
      ? null
      : TimeOfDay(hour: p['hour'] as int, minute: p['minute'] as int),
  completed: p['completed'] as bool,
  durationMinutes: p['duration'] as int?,
  goalId: p['goal'] as String?,
  taskId: p['task'] as String?,
  habitId: p['habit'] as String?,
  timeZone: p['zone'] as String?,
  startTimeValue: p['start'] as String?,
  endTimeValue: p['end'] as String?,
);
