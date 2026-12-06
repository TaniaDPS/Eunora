import 'focus_session_plan.dart';
import 'focus_preparation.dart';
import 'focus_task_completion_store.dart';

/// Resumen temporal de una sesión de enfoque.
/// No persiste en el dispositivo ni envía datos al backend.
class FocusSessionProgress {
  FocusSessionProgress(this.plan, {this.taskCompletionStore});

  final FocusSessionPlan plan;
  final FocusTaskCompletionStore? taskCompletionStore;

  Duration _focusDuration = Duration.zero;
  Duration _restDuration = Duration.zero;
  int _completedBlocks = 0;
  bool durationKnown = true;
  final Set<String> _completedStepIds = <String>{};

  Duration get focusDuration => _focusDuration;
  Duration get restDuration => _restDuration;
  int get focusMinutes => _focusDuration.inMinutes;
  int get completedBlocks => _completedBlocks;

  void restoreDuration(
    Duration duration,
    int blocks, {
    required bool known,
    Duration rest = Duration.zero,
  }) {
    _focusDuration = duration;
    _restDuration = rest;
    _completedBlocks = blocks;
    durationKnown = known;
  }

  int get completedSteps =>
      plan.steps.where((step) => isStepCompleted(step.id)).length;
  int get totalSteps => plan.steps.length;
  double get stepFraction => totalSteps == 0 ? 0 : completedSteps / totalSteps;
  int get stepPercentage => (stepFraction * 100).round();

  bool isStepCompleted(String stepId) {
    if (!plan.steps.any((step) => step.id == stepId)) return false;
    final activityId = plan.preparation.activity?.taskCompletionKey;
    if (activityId != null && taskCompletionStore != null) {
      return taskCompletionStore!.isCompleted(activityId, stepId);
    }
    return _completedStepIds.contains(stepId);
  }

  /// Una sola fuente de verdad para 02.3, 02.4 y 02.5.
  /// No se eliminan tareas completadas: se muestran después de las pendientes.
  List<FocusStep> get pendingSteps => List<FocusStep>.unmodifiable(
    plan.steps.where((step) => !isStepCompleted(step.id)),
  );

  List<FocusStep> get completedStepList => List<FocusStep>.unmodifiable(
    plan.steps.where((step) => isStepCompleted(step.id)),
  );

  List<FocusStep> get orderedSteps =>
      List<FocusStep>.unmodifiable([...pendingSteps, ...completedStepList]);

  String? get currentStepTitle =>
      pendingSteps.isEmpty ? null : pendingSteps.first.title;

  /// Finalizar anticipadamente suma tiempo, pero no un bloque completo.
  /// Se invoca una sola vez por instancia del temporizador.
  void recordFocusBlock({required Duration elapsed, required bool completed}) {
    if (elapsed.isNegative) {
      throw ArgumentError.value(elapsed, 'elapsed', 'No puede ser negativo');
    }
    final bounded = elapsed > plan.focusDuration ? plan.focusDuration : elapsed;
    _focusDuration += bounded;
    if (completed) _completedBlocks++;
  }

  void recordRest(Duration elapsed) {
    if (elapsed.isNegative) {
      throw ArgumentError.value(elapsed, 'elapsed', 'No puede ser negativo');
    }
    final bounded = elapsed > plan.breakDuration ? plan.breakDuration : elapsed;
    _restDuration += bounded;
  }

  void toggleStep(String stepId) {
    if (!plan.steps.any((step) => step.id == stepId)) return;
    final activityId = plan.preparation.activity?.taskCompletionKey;
    if (activityId != null && taskCompletionStore != null) {
      taskCompletionStore!.setCompleted(
        activityId,
        stepId,
        !isStepCompleted(stepId),
      );
      return;
    }
    if (!_completedStepIds.add(stepId)) _completedStepIds.remove(stepId);
  }

  /// La primera tarea todavía pendiente queda identificada como en progreso.
  String? get currentStepId =>
      pendingSteps.isEmpty ? null : pendingSteps.first.id;
}
