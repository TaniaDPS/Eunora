import '../../features/analytics/domain/analytics_report.dart';
import '../../features/analytics/domain/analytics_repository.dart';
import '../../features/analytics/domain/analytics_summary.dart';
import '../../features/goals/domain/progress_data.dart';
import '../../features/wellbeing/data/mood_energy_store.dart';
import '../../features/wellbeing/domain/wellbeing_data.dart';
import '../config/app_config.dart';
import '../calendar_zone.dart';
import 'api_client.dart';
import 'local_content.dart';

class ApiAnalyticsRepository
    implements AnalyticsRepository, AnalyticsHistoryRepository {
  ApiAnalyticsRepository(this.api, this.wellbeing);
  final ApiClient api;
  final MoodEnergyStore wellbeing;

  @override
  Future<AnalyticsReportData> loadReport({
    String period = 'week',
    DateTime? start,
    DateTime? end,
  }) async {
    final profile = await api.sessions.localProfileId();
    if (profile == null) {
      throw const SessionRecoveryException('Recupera tu sesión.');
    }
    final preferences = await api.request(
      'GET',
      'profiles/me/intervention-preferences',
      expectedProfileId: profile,
    ) as Json;
    final zone = preferences['time_zone'] as String? ?? AppConfig.timeZone;
    final query = Uri(
      queryParameters: {
        'period': period,
        'time_zone': zone,
        if (start != null) 'start_date': localDate(start),
        if (end != null) 'end_date': localDate(end),
      },
    ).query;
    return AnalyticsReportData(
      await api.request(
        'GET',
        'analytics/report?$query',
        expectedProfileId: profile,
      ) as Json,
    );
  }

  @override
  Future<AnalyticsSummary> loadSummary() async {
    final report = await loadReport();
    await wellbeing.useCalendarZone(report.zone);
    final last = wellbeing.latest;
    final responses = report.period['intervention_responses'] as Json;
    final requested =
        report.period['requested_intervention_responses'] as Json?;
    final responded = _terminalResponses(responses);
    return AnalyticsSummary(
      isDemo: false,
      goalsCompleted: report.data['goals_completed_current'] as int,
      goalsThisWeek: report.data['goals_completed_in_period_current'] as int,
      focusTotal: analyticsDuration(
        report.period['focus_effective_seconds'] as int?,
      ),
      focusThisWeek: (report.period['focus_unknown_sessions'] as int) > 0
          ? 'Parcial: hay sesiones sin duración conocida · ${report.zone}'
          : 'Registrado esta semana · ${report.zone}',
      wellbeingStatus: last == null ? null : 'Ánimo ${last.mood}/5',
      wellbeingDetail: last == null
          ? null
          : 'Último registro · energía ${last.energy}/5',
      pausesCompleted: report.period['pauses_completed'] as int,
      interventionsResponded: responded,
      requestedInterventionsResponded: requested == null
          ? null
          : _terminalResponses(requested),
      patterns: analyticsFocusPatterns(report),
      usageKind: AnalyticsUsageKind.observed,
      comparisonKind: AnalyticsComparisonKind.precedingEqualElapsedTime,
      usageChange: report.data['usage_change_percent'] == null
          ? null
          : '${report.data['usage_change_percent']}%',
      focusChange: report.data['focus_change_percent'] == null
          ? null
          : '${report.data['focus_change_percent']}%',
      bestDay: null,
    );
  }
}

class ApiWellbeingRepository implements WellbeingRepository {
  ApiWellbeingRepository(this.analytics, this.store);
  final ApiAnalyticsRepository analytics;
  final MoodEnergyStore store;
  @override
  Future<List<WellbeingRecord>> loadRecords() async {
    final report = await analytics.loadReport(period: 'last_31_days');
    await store.useCalendarZone(report.zone);
    await store.refreshHistory();
    final focusByDay = <String, Map<int, int>>{};
    for (final hour in report.hourly) {
      final seconds = hour['focus_effective_seconds'] as int?;
      if (seconds == null ||
          seconds <= 0 ||
          (hour['focus_unknown_sessions'] as int? ?? 0) > 0) {
        continue;
      }
      final local = CalendarZone.at(
        DateTime.parse(hour['start'] as String),
        report.zone,
      );
      final date = localDate(local);
      final totals = focusByDay.putIfAbsent(date, () => <int, int>{});
      totals.update(
        local.hour,
        (value) => value + seconds,
        ifAbsent: () => seconds,
      );
    }
    return [
      for (final day in report.daily)
        WellbeingRecord(
          day: DateTime.parse(day['label'] as String),
          focusMinutes:
              day['focus_unknown_sessions'] == 0 &&
                  day['focus_effective_seconds'] != null
              ? (day['focus_effective_seconds'] as int) ~/ 60
              : null,
          focusSecondsByHour: day['focus_unknown_sessions'] == 0
              ? focusByDay[day['label']] ?? const <int, int>{}
              : const <int, int>{},
          socialMinutes:
              day['usage_boundary_windows'] == 0 &&
                  day['usage_excluded_windows'] == 0 &&
                  (((day['usage_by_category'] as Json)['unknown'] as int?) ??
                          0) ==
                      0 &&
                  day['usage_complete_coverage_seconds'] ==
                      DateTime.parse(day['end'] as String)
                          .difference(DateTime.parse(day['start'] as String))
                          .inSeconds &&
                  (day['usage_by_category'] as Json).containsKey('social')
              ? ((day['usage_by_category'] as Json)['social'] as int) ~/ 60
              : null,
          // Missing legacy progress history must not become a negative example.
          goalsCompleted: (day['goals_completed_events'] as int) > 0
              ? day['goals_completed_events'] as int
              : null,
        ),
    ];
  }
}

class ApiProgressRepository implements ProgressRepository {
  ApiProgressRepository(this.analytics);
  final ApiAnalyticsRepository analytics;
  @override
  Future<ProgressOverview> loadOverview() async {
    final report = await analytics.loadReport();
    final responses = report.period['intervention_responses'] as Json;
    final requested =
        report.period['requested_intervention_responses'] as Json?;
    return ProgressOverview(
      goalsCompletedThisWeek:
          report.data['goals_completed_in_period_current'] as int,
      // Personal progress includes all real accepted suggestions.
      interventionsTaken:
          (responses['accepted'] as int? ?? 0) +
          (requested?['accepted'] as int? ?? 0),
      pausesTaken: report.period['pauses_completed'] as int,
    );
  }
}

// Each intervention permits only one terminal response. Postponements may repeat.
int _terminalResponses(Json responses) => [
  'accepted',
  'dismissed',
  'rejected',
  'intentional_use',
].fold<int>(0, (sum, action) => sum + (responses[action] as int? ?? 0));

/// Conclusión descriptiva semanal, no una medición de concentración.
/// Exige cuatro días con enfoque registrado y un máximo único.
List<AnalyticsPattern> analyticsFocusPatterns(AnalyticsReportData report) {
  if ((report.period['focus_unknown_sessions'] as int? ?? 0) > 0) {
    return const [];
  }
  final totals = List<int>.filled(4, 0);
  final days = <String>{};
  for (final bucket in report.hourly) {
    final seconds = bucket['focus_effective_seconds'] as int?;
    if (seconds == null || seconds <= 0) continue;
    final start = DateTime.parse(bucket['start'] as String);
    final local = CalendarZone.at(start, report.zone);
    days.add('${local.year}-${local.month}-${local.day}');
    totals[local.hour ~/ 6] += seconds;
  }
  if (days.length < 4) return const [];
  final maximum = totals.reduce((a, b) => a > b ? a : b);
  if (totals.where((value) => value == maximum).length != 1) {
    return const [];
  }
  final index = totals.indexOf(maximum);
  final label = ['madrugada', 'mañana', 'tarde', 'noche'][index];
  return [
    AnalyticsPattern(
      id: 'focus-time-of-day',
      title: 'Más tiempo de enfoque por la $label',
      description:
          'Esta semana registraste ${analyticsDuration(maximum)} '
          'entre las ${index * 6}:00 y las ${(index + 1) * 6}:00.',
      iconAsset: 'assets/icons/features/clock.png',
    ),
  ];
}
