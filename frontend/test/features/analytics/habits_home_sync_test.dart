import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/habits/habits.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';

void main() {
  test('Inicio lee el mismo estado del hábito que Mis hábitos', () async {
    final today = DateTime(2026, 10, 30); // viernes
    final habits = InMemoryHabitRepository([
      Habit(
        id: 'daily-water',
        title: 'Tomar agua',
        category: 'Bienestar',
        frequency: HabitFrequency.daily,
        targetPerWeek: 7,
        completedDates: const {},
      ),
    ]);
    final home = DemoHomeRepository(date: today, habitRepository: habits);

    final before = await home.loadToday();
    expect(before.metrics.completedHabits, 0);
    expect(before.metrics.totalHabits, 1);

    await habits.setCompleted(
      habitId: 'daily-water',
      date: today,
      completed: true,
    );

    final after = await home.loadToday();
    expect(after.metrics.completedHabits, 1);
    expect(after.metrics.totalHabits, 1);
  });

  test('Inicio incluye hábitos flexibles en el resumen diario sin asignarles horario fijo', () async {
    final today = DateTime(2026, 10, 30);
    final habits = InMemoryHabitRepository([
      Habit(
        id: 'flexible-walk',
        title: 'Caminar',
        category: 'Bienestar',
        frequency: HabitFrequency.timesPerWeek,
        targetPerWeek: 3,
        completedDates: const {},
      ),
    ]);
    final dashboard = await DemoHomeRepository(
      date: today,
      habitRepository: habits,
    ).loadToday();

    expect(dashboard.metrics.completedHabits, 0);
    expect(dashboard.metrics.totalHabits, 1);
  });

  test('el progreso semanal ignora registros de semanas anteriores', () {
    final habit = Habit(
      id: 'reading',
      title: 'Leer',
      category: 'Personal',
      frequency: HabitFrequency.daily,
      targetPerWeek: 7,
      completedDates: {
        DateTime(2026, 10, 19), // lunes de la semana anterior
        DateTime(2026, 10, 26), // lunes de la semana actual
        DateTime(2026, 10, 28), // miércoles de la semana actual
      },
    );

    expect(habit.completedInWeek(DateTime(2026, 10, 30)), 2);
  });
}
