import '../../focus/domain/focus_task_completion_store.dart';
import '../domain/goals_data.dart';

/// Datos locales durante esta ejecución; SIN persistencia entre reinicios.
/// El par objetivo/tarea es el mismo que usa el temporizador de Enfoque.
class SharedGoalsRepository extends GoalsRepository {
  SharedGoalsRepository({
    required this.taskCompletionStore,
    bool seedDemo = false,
  }) {
    if (seedDemo) _seed();
  }
  final FocusTaskCompletionStore taskCompletionStore;
  final Map<String, EunoraGoal> _goals = {};
  final Set<String> _archived = {};

  void _seed() {
    _goals.addAll({
      'demo-mental': const EunoraGoal(
        id: 'demo-mental',
        title: 'Cuidar mi salud mental',
        category: GoalCategory.wellbeing,
        duration: GoalDuration.continuous,
        steps: [
          GoalStep(id: 'mental-1', title: 'Respirar conscientemente'),
          GoalStep(id: 'mental-2', title: 'Registrar cómo me siento'),
          GoalStep(id: 'mental-3', title: 'Tomar una pausa'),
          GoalStep(id: 'mental-4', title: 'Meditar unos minutos'),
        ],
      ),
      'demo-proyecto': const EunoraGoal(
        id: 'demo-proyecto',
        title: 'Trabajo proyecto',
        category: GoalCategory.study,
        duration: GoalDuration.thisMonth,
        steps: [
          GoalStep(id: 'paso-borrador', title: 'Revisar el borrador'),
          GoalStep(id: 'paso-documento', title: 'Completar el documento'),
          GoalStep(id: 'paso-presentacion', title: 'Preparar la presentación'),
          GoalStep(id: 'paso-revision', title: 'Enviar a revisión'),
        ],
      ),
      'demo-leer': const EunoraGoal(
        id: 'demo-leer',
        title: 'Leer un libro',
        category: GoalCategory.personal,
        duration: GoalDuration.noDate,
        steps: [
          GoalStep(id: 'leer-1', title: 'Elegir un libro'),
          GoalStep(id: 'leer-2', title: 'Leer los primeros capítulos'),
          GoalStep(id: 'leer-3', title: 'Terminar el libro'),
        ],
      ),
    });
    // Datos explícitamente simulados de Figma; el proyecto permanece
    // pendiente al inicio para conservar las pruebas existentes de Enfoque.
    for (final id in ['mental-1', 'mental-2', 'mental-3', 'mental-4']) {
      taskCompletionStore.setCompleted('demo-mental', id, true);
    }
    taskCompletionStore.setCompleted('demo-leer', 'leer-1', true);
  }

  EunoraGoal _state(EunoraGoal goal) => goal.copyWith(
    steps: [
      for (final step in goal.steps)
        step.copyWith(
          completed: taskCompletionStore.isCompleted(goal.id, step.id),
        ),
    ],
  );

  @override
  Future<List<EunoraGoal>> loadGoals() async => [
    for (final goal in _goals.values)
      if (!_archived.contains(goal.id)) _state(goal),
  ];
  @override
  Future<EunoraGoal?> loadGoal(String id) async {
    final goal = _goals[id];
    return goal == null || _archived.contains(id) ? null : _state(goal);
  }

  @override
  Future<void> saveGoal(EunoraGoal goal) async {
    if (_archived.contains(goal.id)) throw StateError('Objetivo archivado');
    if (goal.title.trim().isEmpty) throw ArgumentError('Objetivo sin título');
    final uniqueIds = goal.steps.map((step) => step.id).toSet();
    if (uniqueIds.length != goal.steps.length) {
      throw ArgumentError('IDs repetidos');
    }
    final previous = _goals[goal.id];
    if (previous != null) {
      for (final step in previous.steps.where(
        (step) => !uniqueIds.contains(step.id),
      )) {
        taskCompletionStore.setCompleted(goal.id, step.id, false);
      }
    }
    _goals[goal.id] = goal;
    for (final step in goal.steps) {
      taskCompletionStore.setCompleted(goal.id, step.id, step.completed);
    }
    notifyListeners();
  }

  @override
  Future<void> setTaskCompleted(
    String goalId,
    String stepId,
    bool completed,
  ) async {
    final goal = _goals[goalId];
    if (goal == null ||
        _archived.contains(goalId) ||
        !goal.steps.any((step) => step.id == stepId)) {
      throw StateError('No existe esa tarea en el objetivo');
    }
    taskCompletionStore.setCompleted(goalId, stepId, completed);
    notifyListeners();
  }

  @override
  Future<void> deleteGoal(String id) async {
    if (!_goals.containsKey(id)) return;
    _archived.add(id);
    notifyListeners();
  }
}
