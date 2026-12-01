import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/home/home.dart';

void main() {
  test('Las métricas ausentes se distinguen de cero', () {
    const absent = HomeMetrics();
    const zero = HomeMetrics(
      completedHabits: 0,
      totalHabits: 4,
      focusDuration: Duration.zero,
    );
    expect(HomeFormatters.habits(absent), '—');
    expect(HomeFormatters.focus(absent), '—');
    expect(HomeFormatters.habits(zero), '0/4');
    expect(HomeFormatters.focus(zero), '0 min');
  });

  test('El formato reproduce la muestra del diseño', () {
    const metrics = HomeMetrics(
      completedHabits: 3,
      totalHabits: 3,
      focusDuration: Duration(minutes: 270),
    );
    expect(HomeFormatters.habits(metrics), '3/3');
    expect(HomeFormatters.focus(metrics), '4.5 h');
    expect(HomeFormatters.greeting(null), 'Hola');
    expect(HomeFormatters.greeting('Alex'), 'Hola, Alex');
  });

  test(
    'Las actividades mantienen IDs estables y actualización de estado',
    () async {
      final repository = DemoHomeRepository(date: DateTime(2026, 10, 26));
      final before = await repository.loadToday();
      expect(before.activities.length, 4);
      expect(before.activities.first.id, 'demo-rutina');
      await repository.setActivityCompleted(
        activityId: 'demo-proyecto',
        completed: true,
      );
      final after = await repository.loadToday();
      expect(after.activities[1].completed, isTrue);
      expect(before.activities[1].completed, isFalse);
      expect(HomeFormatters.time(after.activities[1].startsAt), '09:00');
    },
  );

  test('El repositorio vacío no atribuye intenciones o métricas', () async {
    final result = await EmptyHomeRepository().loadToday();
    expect(result.currentIntention, isNull);
    expect(result.activities, isEmpty);
    expect(result.metrics.focusDuration, isNull);
  });
}
