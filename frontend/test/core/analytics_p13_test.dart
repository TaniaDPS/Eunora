import 'dart:convert';

import 'package:eunora/core/api/api_analytics.dart';
import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/calendar_zone.dart';
import 'package:eunora/features/analytics/analytics.dart';
import 'package:eunora/features/analytics/domain/analytics_report.dart';
import 'package:eunora/features/analytics/widgets/real_analytics_panel.dart';
import 'package:eunora/features/wellbeing/data/mood_energy_store.dart';
import 'package:eunora/features/wellbeing/domain/wellbeing_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

Json reportFixture({bool missing = false}) {
  final bucket = <String, dynamic>{
    'start': '2026-11-01T04:00:00Z',
    'end': '2026-11-02T05:00:00Z',
    'label': '2026-11-01',
    'usage_seconds': missing ? null : 900,
    'focus_effective_seconds': missing ? null : 1200,
    'usage_by_category': missing
        ? <String, dynamic>{}
        : {'social': 300, 'study': 600},
    'usage_windows': missing ? 0 : 1,
    'usage_excluded_windows': 0,
    'usage_boundary_windows': 0,
    'usage_partial_windows': 0,
    'usage_coverage_seconds': missing ? 0 : 1800,
    'usage_complete_coverage_seconds': missing ? 0 : 1800,
    'focus_unknown_sessions': 0,
    'focus_completed': 1,
    'pauses_completed': 1,
    'pauses_abandoned': 0,
    'pause_effective_seconds': 60,
    'pause_boundary_executions': 0,
    'pause_unknown_executions': 0,
    'interventions_generated': 2,
    'intervention_responses': {'accepted': 1, 'intentional_use': 1},
    'habits_completed': 2,
    'goals_completed_events': 2,
    'goals_reopened_events': 1,
    'tasks_completed_events': 3,
    'tasks_reopened_events': 1,
  };
  return {
    'schema_version': 'analytics-v1',
    'start_date': '2026-11-01',
    'end_date': '2026-11-01',
    'generated_at': '2026-11-02T05:00:00Z',
    'time_zone': 'America/New_York',
    'period': bucket,
    'comparison': {
      ...bucket,
      'start': '2026-10-31T03:00:00Z',
      'end': '2026-11-01T04:00:00Z',
    },
    'comparison_kind': 'preceding_equal_elapsed_time',
    'usage_change_percent': null,
    'focus_change_percent': null,
    'daily': [bucket],
    'hourly': [
      for (var hour = 0; hour < 25; hour++)
        {
          ...bucket,
          'label': CalendarZone.at(
            DateTime.utc(2026, 11, 1, 4).add(Duration(hours: hour)),
            'America/New_York',
          ).toIso8601String(),
          'start': DateTime.utc(
            2026,
            11,
            1,
            4,
          ).add(Duration(hours: hour)).toIso8601String(),
          'end': DateTime.utc(
            2026,
            11,
            1,
            5,
          ).add(Duration(hours: hour)).toIso8601String(),
          'usage_seconds': null,
          'focus_effective_seconds': hour == 1 ? 1200 : null,
        },
    ],
    'goals_current': 7,
    'goals_completed_current': 4,
    'goals_completed_in_period_current': 1,
    'days_since_profile_creation': 10,
    'profile_created_at': '2026-10-23T04:00:00Z',
    'progress_history_kind': 'recorded_transitions_only',
    'habit_date_kind': 'recorded_habit_calendar_date',
  };
}

class AnalyticsHarness {
  final requests = <http.Request>[];
  bool offline = false;
  Json fixture = reportFixture();
  late final ApiClient api;
  late final MoodEnergyStore store;
  late final ApiAnalyticsRepository analytics;
  AnalyticsHarness() {
    final transport = ApiTransport(
      baseUrl: 'http://analytics/api/v1',
      client: MockClient((request) async {
        requests.add(request);
        if (offline) throw http.ClientException('offline');
        final path = request.url.path;
        final Object data;
        if (path.endsWith('/sessions/anonymous')) {
          data = {'profile_id': 'profile'};
        } else if (path.endsWith('/sessions/me')) {
          data = {'id': 'profile'};
        } else if (path.endsWith('/intervention-preferences')) {
          data = {'time_zone': 'America/New_York'};
        } else if (path.endsWith('/analytics/report')) {
          data = fixture;
        } else if (path.endsWith('/privacy/consents')) {
          data = [
            {
              'consent_type': 'wellbeing_history',
              'is_active': false,
              'is_current': false,
            },
          ];
        } else if (path.endsWith('/wellbeing-check-ins')) {
          data = <Json>[];
        } else {
          throw StateError('Unexpected $path');
        }
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    api = ApiClient(
      transport,
      AnonymousSessions(transport, MemoryCredentials()),
    );
    store = MoodEnergyStore(api: api);
    analytics = ApiAnalyticsRepository(api, store);
  }
}

class HistoryFake implements AnalyticsHistoryRepository {
  final periods = <String>[];
  bool failure = false;
  @override
  Future<AnalyticsReportData> loadReport({
    String period = 'week',
    DateTime? start,
    DateTime? end,
  }) async {
    periods.add(period);
    if (failure) throw StateError('offline');
    return AnalyticsReportData(reportFixture(missing: period == 'month'));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('API summary maps actual seconds and period counts instead of all current goals', () async {
    final h = AnalyticsHarness();
    await h.api.sessions.connect();
    await h.store.save(mood: 4, energy: 2, note: 'NOTA PRIVADA');
    final summary = await h.analytics.loadSummary();
    expect(summary.focusTotal, '20 min 0 s');
    expect(summary.goalsCompleted, 4);
    expect(summary.goalsThisWeek, 1);
    expect(summary.pausesCompleted, 1);
    expect(summary.interventionsResponded, 2);
    expect(summary.requestedInterventionsResponded, isNull);
    expect(summary.patterns, isEmpty);
    expect(summary.wellbeingStatus, 'Ánimo 4/5');
    expect(summary.usageChange, isNull);
    expect(summary.usageKind, AnalyticsUsageKind.observed);
    expect(
      summary.comparisonKind,
      AnalyticsComparisonKind.precedingEqualElapsedTime,
    );
    final progress = await ApiProgressRepository(h.analytics).loadOverview();
    expect(progress.goalsCompletedThisWeek, 1);
    expect(progress.pausesTaken, 1);
    expect(progress.interventionsTaken, 1);
    expect(progress.goalsPlannedThisWeek, isNull);
    expect(h.requests.any((r) => r.body.contains('NOTA PRIVADA')), false);
  });

  test('ANA01: solo respuestas definitivas y pausas completadas', () async {
    final h = AnalyticsHarness();
    await h.api.sessions.connect();
    final period = h.fixture['period'] as Json;
    period['intervention_responses'] = {
      'accepted': 1,
      'dismissed': 2,
      'intentional_use': 1,
      'rejected': 1,
      'postponed': 5,
    };
    period['pauses_completed'] = 3;
    period['pauses_abandoned'] = 4;
    final summary = await h.analytics.loadSummary();
    expect(summary.interventionsResponded, 5);
    expect(summary.pausesCompleted, 3);
  });

  test(
    'P2 separates terminal responses and retains personal progress',
    () async {
      final h = AnalyticsHarness();
      await h.api.sessions.connect();
      final period = h.fixture['period'] as Json;
      period['intervention_responses'] = {'accepted': 1, 'postponed': 2};
      period['requested_intervention_responses'] = {
        'accepted': 2,
        'rejected': 1,
        'postponed': 4,
      };
      final summary = await h.analytics.loadSummary();
      expect(summary.interventionsResponded, 1);
      expect(summary.requestedInterventionsResponded, 3);
      final progress = await ApiProgressRepository(h.analytics).loadOverview();
      expect(progress.interventionsTaken, 3);
    },
  );

  test('ANA01: patrones de tiempo requieren cuatro días y máximo único', () {
    final fixture = reportFixture();
    final hourly = <Json>[
      for (var day = 1; day <= 4; day++)
        {
          'start': DateTime.utc(2026, 11, day, 20).toIso8601String(),
          'focus_effective_seconds': 60,
        },
    ];
    fixture['hourly'] = hourly.take(3).toList();
    expect(analyticsFocusPatterns(AnalyticsReportData(fixture)), isEmpty);
    fixture['hourly'] = hourly;
    final patterns = analyticsFocusPatterns(AnalyticsReportData(fixture));
    expect(patterns.single.title, contains('tarde'));
    hourly.add({
      'start': '2026-11-01T14:00:00Z',
      'focus_effective_seconds': 240,
    });
    expect(analyticsFocusPatterns(AnalyticsReportData(fixture)), isEmpty);
  });

  for (final changes in [
    (usage: 25, focus: -50),
    (usage: 0, focus: 0),
    (usage: null, focus: 10),
    (usage: 10, focus: null),
    (usage: null, focus: null),
  ]) {
    testWidgets(
      'API comparison labels and nullable percentages at 320px: $changes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final h = AnalyticsHarness();
        await h.api.sessions.connect();
        h.fixture['usage_change_percent'] = changes.usage;
        h.fixture['focus_change_percent'] = changes.focus;
        final summary = await h.analytics.loadSummary();
        expect(
          summary.usageChange,
          changes.usage == null ? null : '${changes.usage}%',
        );
        expect(
          summary.focusChange,
          changes.focus == null ? null : '${changes.focus}%',
        );
        await tester.pumpWidget(
          MaterialApp(
            home: EunoraAnalyticsPage(
              repository: h.analytics,
              onTabSelected: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        final comparison = find.byKey(const ValueKey('analytics_comparison'));
        if (changes.usage == null && changes.focus == null) {
          expect(comparison, findsNothing);
          expect(find.textContaining('Comparado con'), findsNothing);
          expect(find.text('0%'), findsNothing);
        } else {
          await tester.ensureVisible(comparison);
          await tester.pump();
          expect(find.text('Uso observado'), findsOneWidget);
          expect(
            find.text('Comparado con el periodo anterior de igual duración'),
            findsOneWidget,
          );
          expect(
            find.descendant(of: comparison, matching: find.text('—')),
            findsNWidgets(
              1 +
                  (changes.usage == null ? 1 : 0) +
                  (changes.focus == null ? 1 : 0),
            ),
          );
        }
        expect(find.text('Tiempo recreativo'), findsNothing);
        expect(find.text('Comparado con la semana anterior'), findsNothing);
        expect(
          find.text('Apps productivas no cuentan como tiempo recreativo.'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'missing usage, observed zero and incomplete coverage remain distinct',
    () async {
      final h = AnalyticsHarness();
      await h.api.sessions.connect();
      for (final missing in [true, false]) {
        h.fixture = reportFixture(missing: missing);
        h.fixture['period']['usage_seconds'] = missing ? null : 0;
        h.fixture['period']['usage_by_category'] = <String, dynamic>{};
        h.fixture['period']['usage_partial_windows'] = missing ? 0 : 1;
        final report = await h.analytics.loadReport();
        expect(report.period['usage_seconds'], missing ? isNull : 0);
        expect(report.period['usage_partial_windows'], missing ? 0 : 1);
        final summary = await h.analytics.loadSummary();
        expect(summary.usageChange, isNull);
      }
    },
  );

  test(
    'explicit ranges preserve calendar dates and the selected IANA zone',
    () async {
      final h = AnalyticsHarness();
      await h.api.sessions.connect();
      await h.analytics.loadReport(
        start: DateTime(2026, 11, 1),
        end: DateTime(2026, 11, 2),
      );
      final query = h.requests.last.url.queryParameters;
      expect(query['time_zone'], 'America/New_York');
      expect(query['start_date'], '2026-11-01');
      expect(query['end_date'], '2026-11-02');
    },
  );

  test(
    'local-only records use IANA calendar dates and survive remote failure',
    () async {
      final h = AnalyticsHarness();
      await h.api.sessions.connect();
      await h.store.useCalendarZone('America/New_York');
      await h.store.save(
        mood: 5,
        energy: 3,
        note: 'NOTA PRIVADA',
        recordedAt: DateTime.utc(2026, 11, 1, 1),
      );
      h.offline = true;
      final records = await h.store.mergedWith(
        ApiWellbeingRepository(h.analytics, h.store),
      );
      expect(records.single.day, DateTime(2026, 10, 31));
      expect(records.single.mood, 5);
      expect(records.single.focusMinutes, isNull);
      expect(h.store.analyticsMessage, isNotNull);
      expect(
        await h.store.exportJson(includeNotes: true),
        contains('NOTA PRIVADA'),
      );
      expect(h.requests.any((r) => r.body.contains('NOTA PRIVADA')), false);
    },
  );

  test('DST repeated local hour retains different instants and offsets', () {
    final a = CalendarZone.at(
      DateTime.utc(2026, 11, 1, 5, 30),
      'America/New_York',
    );
    final b = CalendarZone.at(
      DateTime.utc(2026, 11, 1, 6, 30),
      'America/New_York',
    );
    expect(a.hour, 1);
    expect(b.hour, 1);
    expect(a.timeZoneOffset, const Duration(hours: -4));
    expect(b.timeZoneOffset, const Duration(hours: -5));
    expect(b.difference(a), const Duration(hours: 1));
  });

  test(
    'ANA04 API uses actual local hourly focus and excludes unknown days',
    () async {
      final h = AnalyticsHarness();
      await h.api.sessions.connect();
      final records = await ApiWellbeingRepository(
        h.analytics,
        h.store,
      ).loadRecords();
      expect(records.single.focusSecondsByHour, {1: 1200});
      expect(FocusHourEvidence.fromRecords(records), isNull);
      (h.fixture['daily'] as List).first['focus_unknown_sessions'] = 1;
      final incomplete = await ApiWellbeingRepository(
        h.analytics,
        h.store,
      ).loadRecords();
      expect(incomplete.single.focusSecondsByHour, isEmpty);
    },
  );

  test(
    'complete coverage uses the actual social category from Android',
    () async {
      final h = AnalyticsHarness();
      await h.api.sessions.connect();
      (h.fixture['daily'] as List).first['usage_complete_coverage_seconds'] =
          25 * 3600;
      final records = await ApiWellbeingRepository(
        h.analytics,
        h.store,
      ).loadRecords();
      expect(records.single.socialMinutes, 5);
      expect(
        h.requests.any(
          (r) => r.body.contains('mood') || r.body.contains('energy'),
        ),
        false,
      );
    },
  );

  test(
    'incomplete coverage and legacy focus do not become wellbeing correlations',
    () async {
      final h = AnalyticsHarness();
      await h.api.sessions.connect();
      (h.fixture['daily'] as List).first['focus_unknown_sessions'] = 1;
      final records = await ApiWellbeingRepository(
        h.analytics,
        h.store,
      ).loadRecords();
      expect(records.single.focusMinutes, isNull);
      expect(records.single.socialMinutes, isNull);
    },
  );

  test(
    'several observations in one day are not independent daily pattern samples',
    () {
      final day = DateTime(2026, 11, 1);
      final data = [
        for (var hour = 0; hour < 6; hour++)
          WellbeingRecord(
            day: day,
            recordedAt: DateTime(2026, 11, 1, hour),
            mood: hour < 3 ? 5 : 1,
            energy: 3,
            socialMinutes: hour * 10,
          ),
      ];
      expect(
        WellbeingAnalysis(data).patterns(data).where((p) => p.id == 'social'),
        isEmpty,
      );
    },
  );

  testWidgets(
    'real analytics handles 320px, DST hours, period changes and absence of data',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = HistoryFake();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RealAnalyticsPanel(repository: repository),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The zone is used for bucketing, not shown as technical text.
      expect(find.textContaining('America/New_York'), findsNothing);
      expect(find.text('Uso observado'), findsNothing);
      expect(
        find.byKey(const ValueKey('analytics_metric_usage')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('14h 20m'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('real_period_today')));
      await tester.pumpAndSettle();
      expect(repository.periods.last, 'today');
      expect(
        find.byTooltip('entre 00:00 y 04:00 · Enfoque: 20 min 0 s'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('real_period_month')));
      await tester.pumpAndSettle();
      expect(repository.periods.last, 'month');
      expect(find.text('Sin datos'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed report offers recovery without displaying previous demo totals',
    (tester) async {
      final repository = HistoryFake()..failure = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RealAnalyticsPanel(repository: repository),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Reintentar'), findsOneWidget);
      repository.failure = false;
      await tester.tap(find.textContaining('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Uso observado'), findsNothing);
      expect(
        find.byKey(const ValueKey('analytics_metric_usage')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
