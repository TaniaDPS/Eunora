import '../../../goals/domain/goals_data.dart';
import '../../../habits/domain/habit.dart';
import '../../../habits/domain/habit_repository.dart';
import '../../domain/home_dashboard.dart';
import '../../domain/home_repository.dart';

/// Demostración de Inicio. "Trabajo proyecto" comparte objetivo con Enfoque.
/// Los hábitos consultan el mismo repositorio que usa la pantalla Mis hábitos.
class DemoHomeRepository implements HomeRepository {
  DemoHomeRepository({
    DateTime? date,
    DateTime Function()? clock,
    this.goalsRepository,
    this.habitRepository,
  }) : _dateOverride = date == null ? null : habitDay(date),
       _clock = clock ?? DateTime.now {
    _resetActivities(_today);
  }

  final DateTime? _dateOverride;
  final DateTime Function() _clock;
  final GoalsRepository? goalsRepository;
  final HabitRepository? habitRepository;

  late DateTime _activitiesDay;
  late List<AgendaActivity> _activities;

  DateTime get _today => habitDay(_dateOverride ?? _clock());

  DateTime _at(DateTime day, int hour, int minute) =>
      DateTime(day.year, day.month, day.day, hour, minute);

  void _resetActivities(DateTime day) {
    _activitiesDay = day;
    _activities = [
      AgendaActivity(
        id: 'demo-rutina',
        startsAt: _at(day, 8, 0),
        title: 'Rutina de mañana',
        category: AgendaCategory.personal,
        completed: true,
      ),
      AgendaActivity(
        id: 'demo-proyecto',
        startsAt: _at(day, 9, 0),
        title: 'Trabajo proyecto',
        category: AgendaCategory.study,
        completed: false,
      ),
      AgendaActivity(
        id: 'demo-reunion',
        startsAt: _at(day, 11, 30),
        title: 'Reunión de equipo',
        category: AgendaCategory.study,
        completed: false,
      ),
      AgendaActivity(
        id: 'demo-almuerzo',
        startsAt: _at(day, 13, 0),
        title: 'Almuerzo consciente',
        category: AgendaCategory.wellbeing,
        completed: false,
      ),
    ];
  }

  void _ensureActivitiesFor(DateTime day) {
    if (_activitiesDay != day) {
      _resetActivities(day);
    }
  }

  @override
  Future<HomeDashboard> loadToday() async {
    final day = _today;
    _ensureActivitiesFor(day);

    final project = await goalsRepository?.loadGoal('demo-proyecto');
    final habits = await habitRepository?.loadHabits();
    final dueHabits = habits
        ?.where(
          (habit) =>
              habit.active &&
              (_isScheduledToday(habit, day) ||
                  habit.frequency == HabitFrequency.timesPerWeek),
        )
        .toList();

    final activities = [
      for (final activity in _activities)
        if (activity.id != 'demo-proyecto')
          activity
        else if (goalsRepository == null)
          // Compatibilidad con el demo anterior, sin objetivos compartidos.
          activity
        else if (project != null)
          // Si se eliminó el objetivo, su actividad no debe reaparecer.
          AgendaActivity(
            id: activity.id,
            startsAt: activity.startsAt,
            title: project.title,
            category: activity.category,
            completed: project.isCompleted,
            hasFixedTime: activity.hasFixedTime,
          ),
      // Todos los hábitos vinculados a la agenda se reflejan aquí.
      ..._agendaActivities(habits, day),
    ];

    return HomeDashboard(
      date: day,
      displayName: 'Alex',
      currentIntention: const ActiveIntention(
        id: 'demo-intencion',
        title: 'Reducir mi tiempo en redes',
        supportingMessage:
            'No necesitas responder cada notificación inmediatamente',
      ),
      metrics: HomeMetrics(
        completedHabits: dueHabits == null || dueHabits.isEmpty
            ? null
            : dueHabits.where((habit) => habit.isCompletedOn(day)).length,
        totalHabits: dueHabits == null || dueHabits.isEmpty
            ? null
            : dueHabits.length,
        focusDuration: const Duration(minutes: 270),
        energyLabel: 'Bien',
        consciousUseLabel: 'En equilibrio',
      ),
      activities: activities,
    );
  }

  @override
  Future<void> setActivityCompleted({
    required String activityId,
    required bool completed,
  }) async {
    final day = _today;
    _ensureActivitiesFor(day);

    if (activityId.startsWith(_habitPrefix)) {
      await _setHabitAgendaCompleted(
        habitRepository,
        activityId,
        day,
        completed,
      );
      return;
    }

    final index = _activities.indexWhere(
      (activity) => activity.id == activityId,
    );
    if (index < 0) {
      throw StateError('Actividad no encontrada');
    }

    final linked = activityId == 'demo-proyecto'
        ? await goalsRepository?.loadGoal(activityId)
        : null;
    if (activityId == 'demo-proyecto' &&
        goalsRepository != null &&
        linked == null) {
      throw StateError('Actividad no encontrada');
    }

    if (linked != null) {
      await goalsRepository!.setGoalCompleted(activityId, completed);
    }
    _activities[index] = _activities[index].copyWith(completed: completed);
  }
}

/// Modo vacío: sin datos ficticios, pero permite ver hábitos creados en sesión.
class EmptyHomeRepository implements HomeRepository {
  EmptyHomeRepository({
    DateTime? date,
    DateTime Function()? clock,
    this.habitRepository,
  }) : _dateOverride = date == null ? null : habitDay(date),
       _clock = clock ?? DateTime.now;

  final DateTime? _dateOverride;
  final DateTime Function() _clock;
  final HabitRepository? habitRepository;

  DateTime get _today => habitDay(_dateOverride ?? _clock());

  @override
  Future<HomeDashboard> loadToday() async {
    final day = _today;
    final habits = await habitRepository?.loadHabits();
    final dueHabits = habits
        ?.where(
          (habit) =>
              habit.active &&
              (_isScheduledToday(habit, day) ||
                  habit.frequency == HabitFrequency.timesPerWeek),
        )
        .toList();

    return HomeDashboard(
      date: day,
      metrics: HomeMetrics(
        completedHabits: dueHabits == null || dueHabits.isEmpty
            ? null
            : dueHabits.where((habit) => habit.isCompletedOn(day)).length,
        totalHabits: dueHabits == null || dueHabits.isEmpty
            ? null
            : dueHabits.length,
      ),
      activities: _agendaActivities(habits, day),
    );
  }

  @override
  Future<void> setActivityCompleted({
    required String activityId,
    required bool completed,
  }) async {
    final day = _today;
    if (!activityId.startsWith(_habitPrefix)) {
      throw StateError('Actividad no encontrada');
    }
    await _setHabitAgendaCompleted(habitRepository, activityId, day, completed);
  }
}

const _habitPrefix = 'habit:';

bool _isScheduledToday(Habit habit, DateTime day) => switch (habit.frequency) {
  HabitFrequency.daily => true,
  HabitFrequency.specificDays => habit.scheduledDays.contains(day.weekday),
  // Los hábitos semanales son flexibles, no obligatorios cada día.
  HabitFrequency.timesPerWeek => false,
};

bool _showInAgenda(Habit habit, DateTime day) {
  if (!habit.active || !habit.agendaLinked) return false;
  if (habit.frequency == HabitFrequency.timesPerWeek) {
    // El hábito flexible sin horario aparece como pendiente mientras haya
    // cupo semanal, o si hoy se completó (para permitir deshacerlo).
    return habit.completedInWeek(day) < habit.targetPerWeek ||
        habit.isCompletedOn(day);
  }
  return _isScheduledToday(habit, day);
}

AgendaCategory _categoryOf(Habit habit) =>
    switch (habit.category.toLowerCase()) {
      'estudio' => AgendaCategory.study,
      'bienestar' => AgendaCategory.wellbeing,
      'personal' => AgendaCategory.personal,
      _ => AgendaCategory.habits,
    };

/// Solo una cadena HH:mm es un horario real. "20 min" es una duración,
/// no una hora del día; se representa como "Sin hora".
DateTime? _scheduledAt(Habit habit, DateTime day) {
  final raw = habit.scheduledTime;
  if (raw == null || !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(raw)) {
    return null;
  }
  final values = raw.split(':');
  return DateTime(
    day.year,
    day.month,
    day.day,
    int.parse(values[0]),
    int.parse(values[1]),
  );
}

List<AgendaActivity> _agendaActivities(List<Habit>? habits, DateTime day) {
  if (habits == null) return const [];
  final result = <AgendaActivity>[];
  for (final habit in habits) {
    if (!_showInAgenda(habit, day)) continue;
    final scheduled = _scheduledAt(habit, day);
    result.add(
      AgendaActivity(
        id: '$_habitPrefix${habit.id}',
        startsAt: scheduled ?? DateTime(day.year, day.month, day.day, 23, 59),
        title: habit.title,
        category: _categoryOf(habit),
        completed: habit.isCompletedOn(day),
        hasFixedTime: scheduled != null,
        isAgendaItem: false,
      ),
    );
  }
  return result;
}

Future<void> _setHabitAgendaCompleted(
  HabitRepository? repository,
  String activityId,
  DateTime day,
  bool completed,
) async {
  if (repository == null || !activityId.startsWith(_habitPrefix)) {
    throw StateError('No se puede actualizar el hábito');
  }
  final habitId = activityId.substring(_habitPrefix.length);
  final existing = await repository.loadHabits();
  if (!existing.any((habit) => habit.id == habitId && habit.agendaLinked)) {
    throw StateError('Hábito de agenda no encontrado: $habitId');
  }
  await repository.setCompleted(
    habitId: habitId,
    date: day,
    completed: completed,
  );
}
