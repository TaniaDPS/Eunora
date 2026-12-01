/// Modelo de presentación de Progreso (03.6).
/// Ausencia de un dato se expresa como null, nunca como cero ficticio.
enum ProgressGoalKind { wellbeing, study, other }

class ProgressGoal {
  const ProgressGoal({
    required this.id,
    required this.title,
    required this.category,
    required this.completedTasks,
    required this.totalTasks,
    required this.kind,
  });

  final String id;
  final String title;
  final String category;
  final int completedTasks;
  final int totalTasks;
  final ProgressGoalKind kind;

  // Iconos y tonos vinculados a la categoría del objetivo.

  String? get iconAsset => switch (category.toLowerCase()) {
    'personal' => 'assets/icons/features/book.png',

    'estudio' => 'assets/icons/features/task.png',

    'bienestar' || 'cuidado personal' => 'assets/icons/decorative/leaves.png',

    // Conservan los iconos Material originales.
    'trabajo' || 'otro' => null,

    _ => null,
  };

  int get iconColorValue => switch (category.toLowerCase()) {
    'personal' => 0xFFB6538F,
    'estudio' => 0xFF456EAB,
    'bienestar' || 'cuidado personal' => 0xFF7165BE,
    'trabajo' => 0xFF176B66,
    'otro' => 0xFF667980,
    _ => 0xFF667980,
  };

  double get completion => totalTasks > 0
      ? (completedTasks / totalTasks).clamp(0.0, 1.0).toDouble()
      : 0;
}

class ProgressOverview {
  const ProgressOverview({
    this.goalsCompletedThisWeek,
    this.goalsPlannedThisWeek,
    this.habitsCompletedToday,
    this.habitsPlannedToday,
    this.interventionsTaken,
    this.pausesTaken,
    this.helpfulInterventions,
    this.goals = const [],
    this.messages = const [],
    this.suggestions = const [],
  });

  final int? goalsCompletedThisWeek;
  final int? goalsPlannedThisWeek;
  final int? habitsCompletedToday;
  final int? habitsPlannedToday;
  final int? interventionsTaken;
  final int? pausesTaken;
  final int? helpfulInterventions;
  final List<ProgressGoal> goals;
  final List<String> messages;
  final List<String> suggestions;

  int? get breaksAndInterventions {
    if (interventionsTaken == null && pausesTaken == null) {
      return null;
    }
    return (interventionsTaken ?? 0) + (pausesTaken ?? 0);
  }

  bool get hasData =>
      goalsCompletedThisWeek != null ||
      goalsPlannedThisWeek != null ||
      habitsCompletedToday != null ||
      habitsPlannedToday != null ||
      breaksAndInterventions != null ||
      goals.isNotEmpty ||
      messages.isNotEmpty ||
      suggestions.isNotEmpty;

  static const empty = ProgressOverview();
}

abstract class ProgressRepository {
  Future<ProgressOverview> loadOverview();
}

class EmptyProgressRepository implements ProgressRepository {
  @override
  Future<ProgressOverview> loadOverview() async => ProgressOverview.empty;
}
