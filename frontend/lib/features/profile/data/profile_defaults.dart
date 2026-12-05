part of '../profile.dart';

/// Valores temporales usados mientras Perfil todavía no consume el backend.
///
/// Mantenerlos aquí permite reemplazarlos por datos remotos sin buscarlos
/// dentro de la composición visual de cada página.
abstract final class _ProfileDefaults {
  // Resumen del recorrido.
  static const journeyDays = '12';
  static const focusTotal = '6 h 40 m';
  static const reconnectionMoments = '10';

  // Resumen principal.
  static const activePermissions = '2 activos';
  static const dataStatus = 'Revisar';
  static const notificationsStatus = 'Activadas';
  static const interventionsStatus = 'Configurar';

  // Información disponible para sugerencias.

  // Privacidad.
  static const notificationsPermission = true;


  // Recordatorios de foco.
  static const focusRemindersEnabled = true;
  static const postponedSessionReminder = true;
  static const afterPauseReminder = true;
  static const focusReminderFrequency = 'Equilibrada';
  static const activityLeadMinutes = 10;


}
