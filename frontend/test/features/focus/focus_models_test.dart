import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/features/focus/data/home_backed_focus_repository.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';

void main() {
  test(
    'Enfoque usa las actividades actuales del repositorio de Inicio',
    () async {
      final home = DemoHomeRepository(date: DateTime(2026, 10, 26));
      final focus = HomeBackedFocusRepository(
        homeRepository: home,
        previewCompletedGoals: 2,
        previewTotalGoals: 3,
      );
      final before = await focus.loadOverview();
      expect(before.suggestedActivity?.title, 'Trabajo proyecto');
      expect(before.progressText, '2 de 3 objetivos completados');

      await home.setActivityCompleted(
        activityId: 'demo-proyecto',
        completed: true,
      );
      final after = await focus.loadOverview();
      expect(after.suggestedActivity?.title, 'Reunión de equipo');
    },
  );

  test('Sin datos muestra progreso vacío, no métricas inventadas', () async {
    final focus = HomeBackedFocusRepository(
      homeRepository: EmptyHomeRepository(),
    );
    final overview = await focus.loadOverview();
    expect(overview.suggestedActivity, isNull);
    expect(overview.progressText, 'Aún no hay progreso registrado');
  });
}
