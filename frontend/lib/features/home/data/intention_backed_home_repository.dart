import 'package:flutter/services.dart';

import '../domain/home_dashboard.dart';
import '../domain/home_repository.dart';
import '../../intentions/domain/intention_repository.dart';

/// Aplica la intención personal sobre Inicio sin duplicar datos demo ni
/// modificar los contratos de actividad y hábitos.
class IntentionBackedHomeRepository implements HomeRepository {
  const IntentionBackedHomeRepository({
    required this.baseRepository,
    required this.intentionRepository,
  });

  final HomeRepository baseRepository;
  final IntentionRepository intentionRepository;

  @override
  Future<HomeDashboard> loadToday() async {
    final dashboard = await baseRepository.loadToday();
    // En tests o plataformas sin el plugin disponible, Inicio debe seguir
    // funcionando con su fuente original; no se inventan datos nuevos.
    IntentionSelection? selected;
    try {
      selected = await intentionRepository.loadSelection();
    } on MissingPluginException {
      return dashboard;
    }
    if (selected == null) return dashboard;
    return HomeDashboard(
      date: dashboard.date,
      displayName: dashboard.displayName,
      currentIntention: selected.toActiveIntention(),
      metrics: dashboard.metrics,
      activities: dashboard.activities,
    );
  }

  @override
  Future<void> setActivityCompleted({
    required String activityId,
    required bool completed,
  }) => baseRepository.setActivityCompleted(
    activityId: activityId,
    completed: completed,
  );
}
