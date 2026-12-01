import '../domain/habit.dart';
import '../domain/habit_repository.dart';

/// Repositorio local de sesión. No persiste en disco ni envía datos al backend.
class InMemoryHabitRepository implements HabitRepository {
  InMemoryHabitRepository([List<Habit> initial = const []])
    : _habits = List.of(initial);
  final List<Habit> _habits;
  final Set<String> _archived = {};

  @override
  Future<List<Habit>> loadHabits() async =>
      List.unmodifiable(_habits.where((h) => !_archived.contains(h.id)));

  @override
  Future<void> setCompleted({
    required String habitId,
    required DateTime date,
    required bool completed,
  }) async {
    final index = _habits.indexWhere((habit) => habit.id == habitId);
    if (index < 0) throw StateError('Hábito no encontrado: $habitId');
    final dates = Set<DateTime>.of(_habits[index].completedDates);
    final day = habitDay(date);
    if (completed) {
      dates.add(day);
    } else {
      dates.remove(day);
    }
    _habits[index] = _habits[index].copyWith(completedDates: dates);
  }

  @override
  Future<void> saveHabit(Habit habit) async {
    if (_archived.contains(habit.id)) throw StateError('Hábito archivado');
    final index = _habits.indexWhere((item) => item.id == habit.id);
    if (index < 0) {
      _habits.add(habit);
    } else {
      _habits[index] = habit;
    }
  }

  @override
  Future<void> setActive({
    required String habitId,
    required bool active,
  }) async {
    final index = _habits.indexWhere((habit) => habit.id == habitId);
    if (index < 0 || _archived.contains(habitId)) {
      throw StateError('Hábito no disponible: $habitId');
    }
    _habits[index] = _habits[index].copyWith(active: active);
  }

  @override
  Future<void> archiveHabit(String habitId) async {
    final index = _habits.indexWhere((habit) => habit.id == habitId);
    if (index < 0) throw StateError('Hábito no encontrado');
    _archived.add(habitId);
    _habits[index] = _habits[index].copyWith(active: false);
  }
}
