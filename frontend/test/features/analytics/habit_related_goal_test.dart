import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/habits/habits.dart';

void main() {
  test('un hábito conserva el objetivo relacionado al guardarse', () async {
    final repository = InMemoryHabitRepository();

    await repository.saveHabit(
      Habit(
        id: 'habit-reading',
        title: 'Leer diez minutos',
        category: 'Personal',
        frequency: HabitFrequency.daily,
        targetPerWeek: 7,
        relatedGoalId: 'goal-reading',
      ),
    );

    final saved = (await repository.loadHabits()).single;
    expect(saved.relatedGoalId, 'goal-reading');
  });

  test('copyWith conserva el objetivo relacionado al cambiar su estado', () {
    final habit = Habit(
      id: 'habit-water',
      title: 'Tomar agua',
      category: 'Bienestar',
      frequency: HabitFrequency.daily,
      targetPerWeek: 7,
      relatedGoalId: 'goal-health',
    );

    final inactive = habit.copyWith(active: false);

    expect(inactive.active, isFalse);
    expect(inactive.relatedGoalId, 'goal-health');
  });
}
