import '../domain/focus_task_completion_store.dart';

/// Única fuente de verdad LOCAL entre sesiones mientras vive la aplicación.
/// No escribe en disco ni en FastAPI. Nunca compartir entre usuarios.
class InMemoryFocusTaskCompletionStore implements FocusTaskCompletionStore {
  final Map<String, Set<String>> _byActivity = {};
  void clear() => _byActivity.clear();

  @override
  bool isCompleted(String activityId, String stepId) =>
      _byActivity[activityId]?.contains(stepId) ?? false;

  @override
  void setCompleted(String activityId, String stepId, bool completed) {
    if (completed) {
      _byActivity.putIfAbsent(activityId, () => <String>{}).add(stepId);
    } else {
      final steps = _byActivity[activityId];
      steps?.remove(stepId);
      if (steps?.isEmpty ?? false) _byActivity.remove(activityId);
    }
  }
}
