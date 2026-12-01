import '../../home/domain/home_dashboard.dart';

/// Un solo formato de categorías en las pantallas de Enfoque.
abstract final class FocusLabels {
  static String category(AgendaCategory category) => switch (category) {
    AgendaCategory.study => 'Académico',
    AgendaCategory.personal => 'Personal',
    AgendaCategory.wellbeing => 'Bienestar',
    AgendaCategory.habits => 'Hábitos',
    AgendaCategory.other => 'Otro',
    AgendaCategory.work => 'Trabajo',
  };
}
