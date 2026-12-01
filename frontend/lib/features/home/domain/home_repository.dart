import 'home_dashboard.dart';

/// Contrato que no depende de la UI. Un futuro repositorio HTTP implementará
/// estas operaciones cuando se confirmen los endpoints y permisos del backend.
abstract class HomeRepository {
  Future<HomeDashboard> loadToday();

  Future<void> setActivityCompleted({
    required String activityId,
    required bool completed,
  });
}
