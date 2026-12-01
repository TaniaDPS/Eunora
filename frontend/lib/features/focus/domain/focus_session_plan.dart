import 'focus_preparation.dart';

/// Configuración elegida en 02.2 para iniciar una sesión local en 02.3.
/// El modelo es independiente de widgets, HTTP y del origen de los datos.
class FocusSessionPlan {
  FocusSessionPlan({
    required this.preparation,
    required this.focusMinutes,
    required this.breakMinutes,
    required this.quietNotificationsRequested,
    this.message,
  }) {
    if (focusMinutes < 1 || focusMinutes > 180) {
      throw ArgumentError.value(
        focusMinutes,
        'focusMinutes',
        'Debe estar entre 1 y 180',
      );
    }
    if (breakMinutes < 0 || breakMinutes > 60) {
      throw ArgumentError.value(
        breakMinutes,
        'breakMinutes',
        'Debe estar entre 0 y 60',
      );
    }
  }

  final FocusPreparation preparation;
  final int focusMinutes;
  final int breakMinutes;
  final bool quietNotificationsRequested;
  final String? message;

  String? get activityId => preparation.activity?.id;
  String get title => preparation.title;
  List<FocusStep> get steps => preparation.steps;
  String? get currentTask => steps.isEmpty ? null : steps.first.title;
  Duration get focusDuration => Duration(minutes: focusMinutes);
  Duration get breakDuration => Duration(minutes: breakMinutes);
}
