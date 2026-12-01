/// Contrato de estado compartido de tareas, por actividad y por ID estable.
/// Reemplazar el adaptador en memoria por uno persistente cuando exista la API.
abstract class FocusTaskCompletionStore {
  bool isCompleted(String activityId, String stepId);
  void setCompleted(String activityId, String stepId, bool completed);
}
