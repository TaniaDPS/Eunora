import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/features/focus/data/demo/demo_focus_preparation_repository.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';

void main() {
  test(
    '02.2 usa el objetivo seleccionado y tareas de su propia actividad',
    () async {
      final home = DemoHomeRepository(date: DateTime(2026, 10, 26));
      final activities = (await home.loadToday()).activities;
      final project = activities.singleWhere((a) => a.id == 'demo-proyecto');
      final meeting = activities.singleWhere((a) => a.id == 'demo-reunion');
      final repository = DemoFocusPreparationRepository();

      final projectData = await repository.load(activity: project);
      expect(projectData.title, 'Trabajo proyecto');
      expect(
        projectData.steps.map((e) => e.title),
        contains('Revisar el borrador'),
      );
      expect(projectData.steps, hasLength(4));
      expect(projectData.suggestedFocusMinutes, 30);
      expect(projectData.suggestedBreakMinutes, 10);

      final meetingData = await repository.load(activity: meeting);
      expect(meetingData.title, 'Reunión de equipo');
      expect(meetingData.steps, isEmpty);
      expect(meetingData.personalMessage, isNull);
    },
  );

  test(
    'Mensaje editado en demo queda asociado al ID de la actividad',
    () async {
      final home = DemoHomeRepository(date: DateTime(2026, 10, 26));
      final activity = (await home.loadToday()).activities.singleWhere(
        (a) => a.id == 'demo-proyecto',
      );
      final repository = DemoFocusPreparationRepository();
      await repository.saveMessage(
        activity: activity,
        message: 'Terminar el primer borrador',
      );
      final loaded = await repository.load(activity: activity);
      expect(loaded.personalMessage, 'Terminar el primer borrador');
      expect((await repository.load()).personalMessage, isNull);
    },
  );

  test('Enfoque sin actividad no inventa tareas ni objetivo', () async {
    final repository = EmptyFocusPreparationRepository();
    final data = await repository.load();
    expect(data.isFreeFocus, isTrue);
    expect(data.title, 'Enfoque libre');
    expect(data.steps, isEmpty);
    expect(data.personalMessage, isNull);
  });
}
