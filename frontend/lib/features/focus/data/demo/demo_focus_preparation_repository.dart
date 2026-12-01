import '../../../goals/domain/goals_data.dart';
import '../../../home/domain/home_dashboard.dart';
import '../../domain/focus_preparation.dart';
import '../../domain/focus_preparation_repository.dart';

/// Demo de preparación de enfoque. Las tareas del proyecto proceden del mismo
/// repositorio de Objetivos, para que sus títulos e IDs no se dupliquen.
class DemoFocusPreparationRepository implements FocusPreparationRepository {
  DemoFocusPreparationRepository({this.goalsRepository});
  final GoalsRepository? goalsRepository;
  final Map<String, String> _messages = {};

  String _key(AgendaActivity? activity) => activity?.id ?? '__free__';

  @override
  Future<FocusPreparation> load({AgendaActivity? activity}) async {
    final isProject = activity?.id == 'demo-proyecto';
    final goal = activity == null
        ? null
        : await goalsRepository?.loadGoal(activity.goalId ?? activity.id);
    final steps = goal != null
        ? [
            for (final step in goal.steps)
              if (activity?.taskId == null || step.id == activity!.taskId)
                FocusStep(id: step.id, title: step.title),
          ]
        : goalsRepository != null
        ? const <FocusStep>[]
        : isProject
        ? const [
            FocusStep(id: 'paso-borrador', title: 'Revisar el borrador'),
            FocusStep(id: 'paso-documento', title: 'Completar el documento'),
            FocusStep(
              id: 'paso-presentacion',
              title: 'Preparar la presentación',
            ),
            FocusStep(id: 'paso-revision', title: 'Enviar a revisión'),
          ]
        : const <FocusStep>[];
    return FocusPreparation(
      activity: activity,
      goalId: goal?.id,
      suggestedFocusMinutes: 30,
      suggestedBreakMinutes: 10,
      suggestionExplanation:
          'Considerando tu actividad y el tiempo disponible.',
      preferQuietNotifications: true,
      steps: steps,
      personalMessage:
          _messages[_key(activity)] ??
          goal?.supportMessage ??
          (isProject
              ? 'Quiero avanzar un poco y sentirme más tranquilo después.'
              : null),
    );
  }

  @override
  Future<void> saveMessage({
    AgendaActivity? activity,
    required String message,
  }) async {
    _messages[_key(activity)] = message;
  }
}

class EmptyFocusPreparationRepository implements FocusPreparationRepository {
  @override
  Future<FocusPreparation> load({AgendaActivity? activity}) async =>
      FocusPreparation(
        activity: activity,
        steps: const [],
        suggestedFocusMinutes: 30,
        suggestedBreakMinutes: 10,
      );

  @override
  Future<void> saveMessage({
    AgendaActivity? activity,
    required String message,
  }) async {}
}
