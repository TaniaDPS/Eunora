import '../../features/focus/domain/focus_preparation.dart';
import '../../features/focus/domain/focus_preparation_repository.dart';
import '../../features/focus/domain/focus_task_completion_store.dart';
import '../../features/goals/domain/goals_data.dart';
import '../../features/home/domain/home_dashboard.dart';
import '../../features/messages_interventions/domain/context_support.dart';
import 'api_client.dart';
import 'local_content.dart';

class ApiFocusPreparationRepository implements FocusPreparationRepository {
  ApiFocusPreparationRepository(
    this.api,
    this.local,
    this.goals,
    this.tasks, {
    this.support,
  });
  final ApiClient api;
  final LocalContent local;
  final GoalsRepository goals;
  final FocusTaskCompletionStore tasks;
  final ContextSupportRepository? support;
  final Map<String, int> _taskRequests = {};

  @override
  Future<FocusPreparation> load({AgendaActivity? activity}) async {
    final taskKey = activity?.taskCompletionKey;
    final request = taskKey == null ? 0 : (_taskRequests[taskKey] ?? 0) + 1;
    if (taskKey != null) _taskRequests[taskKey] = request;
    EunoraGoal? goal;
    if (activity?.goalId != null && !activity!.isAgendaItem) {
      goal = await goals.loadGoal(activity.goalId!);
      if (goal == null ||
          goal.isCompleted ||
          (activity.taskId != null &&
              !goal.steps.any(
                (s) => s.id == activity.taskId && !s.completed,
              ))) {
        throw const ApiException(
          409,
          'El objetivo o la tarea ya no está disponible. Elige otra opción.',
        );
      }
    } else if (activity != null) {
      final row =
          await api.request('GET', 'agenda/items/${activity.id}') as Json;
      final label = await local.read(
        'agenda',
        row['client_agenda_item_id'] as String,
      );
      // Resolve real task ownership, including agenda rows from other clients.
      final taskId = row['goal_task_id'] as String?;
      if (taskId != null) {
        for (final candidate in await goals.loadGoals()) {
          if (candidate.steps.any((s) => s.id == taskId)) {
            goal = candidate;
            break;
          }
        }
      } else if (label['goal_id'] != null) {
        goal = await goals.loadGoal(label['goal_id'] as String);
      }
    }
    final steps = <FocusStep>[];
    for (final step in goal?.steps ?? <GoalStep>[]) {
      if (activity?.taskId != null && step.id != activity!.taskId) continue;
      if (taskKey != null && _taskRequests[taskKey] == request) {
        tasks.setCompleted(taskKey, step.id, step.completed);
      }
      steps.add(FocusStep(id: step.id, title: step.title));
    }
    final message = await local.read('focus_messages', activity?.id ?? 'free');
    ContextSupportData? context;
    try {
      context = await support?.load(trigger: 'start', goalId: goal?.id);
    } catch (_) {
      // Optional support must not replace the user's preset or block preparation.
    }
    return FocusPreparation(
      activity: activity,
      goalId: goal?.id,
      steps: steps,
      suggestedFocusMinutes: context?.focusMinutes,
      suggestedBreakMinutes: context?.breakMinutes,
      suggestionExplanation:
          context?.reason ??
          'No pudimos consultar el historial. Elige la duración de tu sesión.',
      suggestionSource: 'rules',
      contextMessage: context?.message,
      personalMessage: message['text'] as String? ?? goal?.supportMessage,
    );
  }

  @override
  Future<void> saveMessage({
    AgendaActivity? activity,
    required String message,
  }) =>
      local.write('focus_messages', activity?.id ?? 'free', {'text': message});
}
