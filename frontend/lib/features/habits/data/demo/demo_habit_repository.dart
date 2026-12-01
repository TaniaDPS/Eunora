import '../../domain/habit.dart';
import '../in_memory_habit_repository.dart';

/// Datos exclusivamente demostrativos, inspirados en la pantalla 03.10 de Figma.
class DemoHabitRepository extends InMemoryHabitRepository {
  DemoHabitRepository({DateTime? today})
    : super(_seed(today ?? DateTime.now()));

  static List<Habit> _seed(DateTime today) {
    final monday = habitDay(today).subtract(Duration(days: today.weekday - 1));
    DateTime day(int offset) => habitDay(monday.add(Duration(days: offset)));
    return [
      Habit(
        id: 'demo-habit-reading',
        title: 'Leer un libro',
        category: 'Estudio',
        frequency: HabitFrequency.daily,
        targetPerWeek: 7,
        completedDates: {day(0), day(1), day(2), day(4)},
        scheduledTime: '20 min',
      ),
      Habit(
        id: 'demo-habit-emotion',
        title: 'Registrar cómo me siento',
        category: 'Bienestar',
        frequency: HabitFrequency.specificDays,
        targetPerWeek: 3,
        completedDates: {day(1), day(3)},
        scheduledDays: const [2, 4, 7],
        scheduledTime: '20:00',
      ),
      Habit(
        id: 'demo-habit-walk',
        title: 'Caminar y despejarme',
        category: 'Bienestar',
        frequency: HabitFrequency.timesPerWeek,
        targetPerWeek: 3,
        completedDates: {day(0), day(2)},
        agendaLinked: false,
      ),
    ];
  }
}

class EmptyHabitRepository extends InMemoryHabitRepository {
  EmptyHabitRepository() : super();
}
