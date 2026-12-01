import '../../home/domain/home_dashboard.dart';

/// Contenido de preparación de sesión. No contiene widgets ni datos de ejemplo.
/// La actividad mantiene su ID para conectar con las sesiones del backend.
class FocusPreparation {
  FocusPreparation({
    required this.activity,
    required List<FocusStep> steps,
    required this.suggestedFocusMinutes,
    required this.suggestedBreakMinutes,
    this.suggestionExplanation,
    this.personalMessage,
    this.contextMessage,
    this.suggestionSource,
    this.preferQuietNotifications = false,
    this.goalId,
  }) : steps = List.unmodifiable(steps);

  final AgendaActivity? activity;
  final String? goalId;
  final List<FocusStep> steps;
  final int? suggestedFocusMinutes;
  final int? suggestedBreakMinutes;
  final String? suggestionExplanation;
  final String? personalMessage;
  final String? contextMessage;
  final String? suggestionSource;

  /// Preferencia local: NO cambia el modo No molestar de Android.
  final bool preferQuietNotifications;

  bool get isFreeFocus => activity == null;
  String get title => activity?.title ?? 'Enfoque libre';
}

class FocusStep {
  const FocusStep({required this.id, required this.title});
  final String id;
  final String title;
}
