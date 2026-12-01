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
  static const focusRemindersStatus = 'Activados';
  static const interventionsStatus = 'Configurar';

  // Información disponible para sugerencias.
  static const goalsAndHabitsDataStatus = 'Usado';
  static const sessionsAndInterventionsDataStatus = 'Usado';
  static const moodAndEnergyDataStatus = 'Opcional';

  // Privacidad.
  static const notificationsPermission = true;
  static const calendarPermission = false;

  // Notificaciones.
  static const notificationsEnabled = true;
  static const interventionNotifications = true;
  static const habitNotifications = true;
  static const weeklySummaryNotifications = true;
  static const silentHoursEnabled = true;
  static const silentFromHour = 22;
  static const silentUntilHour = 8;

  // Recordatorios de foco.
  static const focusRemindersEnabled = true;
  static const postponedSessionReminder = true;
  static const afterPauseReminder = true;
  static const focusReminderFrequency = 'Equilibrada';
  static const activityLeadMinutes = 10;

  // Intervenciones.
  static const interventionsEnabled = true;
  static const intentionDeviation = true;
  static const longSession = true;
  static const helpfulPattern = true;
  static const selectedSupport = <String>{'Calmarme', 'Despejarme'};
}
