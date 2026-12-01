import '../domain/home_dashboard.dart';

/// Presentación de datos: mantiene los formatos fuera de los widgets.
abstract final class HomeFormatters {
  static String greeting(String? displayName) {
    final name = displayName?.trim();
    return name == null || name.isEmpty ? 'Hola' : 'Hola, $name';
  }

  static String habits(HomeMetrics metrics) {
    final done = metrics.completedHabits;
    final total = metrics.totalHabits;
    if (done == null || total == null) return '—';
    return '$done/$total';
  }

  static String focus(HomeMetrics metrics) {
    final duration = metrics.focusDuration;
    if (duration == null) return '—';
    final minutes = duration.inMinutes;
    if (minutes < 60) return '$minutes min';
    if (minutes % 60 == 0) return '${minutes ~/ 60} h';
    if (minutes % 30 == 0) {
      return '${(minutes / 60).toStringAsFixed(1)} h';
    }
    return '${minutes ~/ 60} h ${minutes % 60} min';
  }

  static String labelOrEmpty(String? value) {
    final label = value?.trim();
    return label == null || label.isEmpty ? '—' : label;
  }

  static String time(DateTime localDateTime) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(localDateTime.hour)}:${two(localDateTime.minute)}';
  }

  static String category(AgendaCategory category) => switch (category) {
    AgendaCategory.personal => 'Personal',
    AgendaCategory.study => 'Estudio',
    AgendaCategory.wellbeing => 'Bienestar',
    AgendaCategory.habits => 'Hábitos',
    AgendaCategory.other => 'Otra',
    AgendaCategory.work => 'Trabajo',
  };
}
