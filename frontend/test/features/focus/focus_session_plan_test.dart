import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/focus/domain/focus_preparation.dart';
import 'package:eunora/features/focus/domain/focus_session_plan.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';

void main() {
  final activity = AgendaActivity(
    id: 'activity-123',
    startsAt: DateTime(2026, 10, 26, 9),
    title: 'Trabajo proyecto',
    category: AgendaCategory.study,
    completed: false,
  );

  test('02.3 conserva actividad, tarea, mensaje y duración de 02.2', () {
    final prep = FocusPreparation(
      activity: activity,
      steps: const [FocusStep(id: 'step-1', title: 'Revisar el borrador')],
      suggestedFocusMinutes: 30,
      suggestedBreakMinutes: 10,
    );
    final plan = FocusSessionPlan(
      preparation: prep,
      focusMinutes: 45,
      breakMinutes: 15,
      quietNotificationsRequested: true,
      message: 'Voy a concentrarme',
    );
    expect(plan.activityId, 'activity-123');
    expect(plan.title, 'Trabajo proyecto');
    expect(plan.currentTask, 'Revisar el borrador');
    expect(plan.focusDuration, const Duration(minutes: 45));
    expect(plan.breakDuration, const Duration(minutes: 15));
    expect(plan.message, 'Voy a concentrarme');
  });

  test('enfoque libre no inventa actividad ni tarea', () {
    final plan = FocusSessionPlan(
      preparation: FocusPreparation(
        activity: null,
        steps: const [],
        suggestedFocusMinutes: 30,
        suggestedBreakMinutes: 10,
      ),
      focusMinutes: 25,
      breakMinutes: 5,
      quietNotificationsRequested: false,
    );
    expect(plan.activityId, isNull);
    expect(plan.title, 'Enfoque libre');
    expect(plan.currentTask, isNull);
  });

  test('duraciones inválidas se rechazan', () {
    final prep = FocusPreparation(
      activity: null,
      steps: const [],
      suggestedFocusMinutes: 30,
      suggestedBreakMinutes: 10,
    );
    expect(
      () => FocusSessionPlan(
        preparation: prep,
        focusMinutes: 0,
        breakMinutes: 5,
        quietNotificationsRequested: false,
      ),
      throwsArgumentError,
    );
    expect(
      () => FocusSessionPlan(
        preparation: prep,
        focusMinutes: 30,
        breakMinutes: 61,
        quietNotificationsRequested: false,
      ),
      throwsArgumentError,
    );
  });
}
