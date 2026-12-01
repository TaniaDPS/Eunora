import 'habit.dart';

abstract class HabitRepository {
  Future<List<Habit>> loadHabits();
  Future<void> setCompleted({
    required String habitId,
    required DateTime date,
    required bool completed,
  });
  Future<void> saveHabit(Habit habit);
  Future<void> setActive({required String habitId, required bool active});
  Future<void> archiveHabit(String habitId);
}
