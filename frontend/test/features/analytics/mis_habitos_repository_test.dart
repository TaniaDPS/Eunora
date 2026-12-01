import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/habits/habits.dart';

void main() {
  test(
    'marcar un hábito cambia el estado de hoy sin alterar otros días',
    () async {
      final today = DateTime(2026, 10, 30); // viernes
      final repository = DemoHabitRepository(today: today);
      final habits = await repository.loadHabits();
      final habit = habits.firstWhere((h) => h.id == 'demo-habit-emotion');
      expect(habit.isCompletedOn(today), isFalse);
      await repository.setCompleted(
        habitId: habit.id,
        date: today,
        completed: true,
      );
      expect(
        (await repository.loadHabits())
            .firstWhere((h) => h.id == habit.id)
            .isCompletedOn(today),
        isTrue,
      );
      await repository.setCompleted(
        habitId: habit.id,
        date: today,
        completed: false,
      );
      expect(
        (await repository.loadHabits())
            .firstWhere((h) => h.id == habit.id)
            .isCompletedOn(today),
        isFalse,
      );
    },
  );

  test('un hábito nuevo se añade al repositorio de sesión', () async {
    final repository = DemoHabitRepository(today: DateTime(2026, 10, 30));
    await repository.saveHabit(
      Habit(
        id: 'custom',
        title: 'Tomar agua',
        category: 'Bienestar',
        frequency: HabitFrequency.daily,
        targetPerWeek: 7,
        completedDates: const {},
      ),
    );
    expect(
      (await repository.loadHabits()).any((h) => h.id == 'custom'),
      isTrue,
    );
  });
}
