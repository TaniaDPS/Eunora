import '../../features/analytics/domain/analytics_report.dart';
import '../../features/analytics/domain/analytics_repository.dart';
import '../../features/analytics/domain/analytics_summary.dart';
import '../../features/goals/domain/progress_data.dart';
import '../../features/wellbeing/data/mood_energy_store.dart';
import '../../features/wellbeing/domain/wellbeing_data.dart';
import '../config/app_config.dart';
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
      patterns: const [],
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
    return [
      for (final day in report.daily)
        WellbeingRecord(
          day: DateTime.parse(day['label'] as String),
          focusMinutes:
              day['focus_unknown_sessions'] == 0 &&
                  day['focus_effective_seconds'] != null
              ? (day['focus_effective_seconds'] as int) ~/ 60
              : null,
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
    return ProgressOverview(
      goalsCompletedThisWeek:
          report.data['goals_completed_in_period_current'] as int,
      interventionsTaken: responses['accepted'] as int? ?? 0,
      pausesTaken: report.period['pauses_completed'] as int,
    );
  }
}
