import 'dart:async';

import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/usage/usage_capture_controller.dart';
import 'package:eunora/core/usage/usage_metric_uploader.dart';
import 'package:eunora/features/analytics/domain/analytics_report.dart';
import 'package:eunora/features/analytics/pages/analytics_times_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/analytics_p13_test.dart' show reportFixture;
import '../../core/api_focus_sessions_test.dart' show FocusHarness, FocusServer;
import '../../core/usage_capture_test.dart' show UsagePlatform;

class _Reports implements AnalyticsHistoryRepository {
  Map<String, dynamic> data = reportFixture();
  final requests = <(String, DateTime?, DateTime?)>[];
  bool fail = false;

  @override
  Future<AnalyticsReportData> loadReport({
    String period = 'week',
    DateTime? start,
    DateTime? end,
  }) async {
    requests.add((period, start, end));
    if (fail) throw StateError('Report unavailable');
    return AnalyticsReportData(data);
  }
}

class _Capture extends UsageCaptureController {
  _Capture(FocusHarness harness)
    : super(
        settings: ApiSettings(harness.api),
        focus: harness.sessions,
        platform: UsagePlatform(),
        uploader: UsageMetricUploader(
          settings: ApiSettings(harness.api),
          focus: harness.sessions,
          platform: UsagePlatform(),
        ),
      );

  Completer<void>? gate;
  int refreshes = 0;

  @override
  Future<void> refreshForAnalytics() async {
    refreshes++;
    await gate?.future;
  }

  void emit({
    String permission = 'granted',
    String state = 'no_active_focus',
    String uploadState = 'idle',
    int pending = 0,
    int buffered = 0,
    int confirmed = 0,
    bool readFailed = false,
  }) {
    snapshot = {
      'permission': permission,
      'state': state,
      'running': false,
      'read_failed': readFailed,
    };
    uploader!.snapshot = {
      'state': uploadState,
      'pending': pending,
      'buffered_windows': buffered,
      'confirmed': confirmed,
    };
    notifyListeners();
  }
}

void main() {
  Future<void> pullToRefresh(WidgetTester tester) async {
    final scroll = find.byKey(const ValueKey('times_scroll'));
    // Pull from the top even after a prior tap scrolled a chart or filter into view.
    final period = find.byKey(const ValueKey('real_period_today'));
    Scrollable.of(tester.element(period)).position.jumpTo(0);
    await tester.pump();
    await tester.dragFrom(
      tester.getTopLeft(scroll) + const Offset(140, 35),
      const Offset(0, 360),
    );
    // Allow the indicator to snap into place and invoke onRefresh, including
    // tests that intentionally leave the upload future pending.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> mount(
    WidgetTester tester,
    _Reports repository,
    double width, {
    UsageCaptureController? capture,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsTimesPage(
          isDemo: false,
          onTabSelected: (_) {},
          historyRepository: repository,
          usageCapture: capture,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'manual refresh shows a temporary bottom notice, not an inline message',
    (tester) async {
      final repository = _Reports();
      final capture = _Capture(FocusHarness(FocusServer()));
      addTearDown(capture.dispose);
      capture.emit(pending: 1, uploadState: 'waiting');
      await mount(tester, repository, 360, capture: capture);
      expect(
        find.text('Hay registros pendientes de actualización.'),
        findsNothing,
      );
      await pullToRefresh(tester);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Hay registros pendientes de actualización.'),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(
        find.text('Hay registros pendientes de actualización.'),
        findsNothing,
      );
    },
  );

  testWidgets('ANA03 caption follows the confirmed API period', (tester) async {
    final repository = _Reports();
    repository.data['start_date'] = '2026-12-07';
    repository.data['end_date'] = '2026-12-07';
    repository.data['daily'] = <Map<String, dynamic>>[];
    repository.data['hourly'] = <Map<String, dynamic>>[];
    await mount(tester, repository, 320);
    final caption = find.byKey(const ValueKey('real_period_caption'));
    Finder label(String text) =>
        find.descendant(of: caption, matching: find.text(text));
    expect(label('7 al 13 de diciembre de 2026'), findsOneWidget);
    final center = tester.getCenter(caption).dx;
    expect(
      tester.getCenter(find.text('Uso de apps vs. enfoque')).dx,
      closeTo(center, .1),
    );
    expect(find.byKey(const ValueKey('analytics_chart_legend')), findsNothing);
    expect(find.text('Uso observado'), findsNothing);
    final filter = find.byKey(const ValueKey('analytics_recreational_filter'));
    final today = find.byKey(const ValueKey('real_period_today'));
    expect(
      tester.getBottomRight(filter).dy,
      lessThan(tester.getTopLeft(today).dy),
    );
    await tester.tap(find.byKey(const ValueKey('real_period_today')));
    await tester.pumpAndSettle();
    expect(label('7 de diciembre de 2026'), findsOneWidget);
    repository.data['start_date'] = '2026-12-01';
    await tester.tap(find.byKey(const ValueKey('real_period_month')));
    await tester.pumpAndSettle();
    expect(label('Diciembre de 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 360.0]) {
    testWidgets(
      'API chart uses daily seconds, simultaneous bars, selection and categories at $width px',
      (tester) async {
        final repository = _Reports();
        final bucket = repository.data['period'] as Map<String, dynamic>;
        bucket['usage_seconds'] = 2700;
        bucket['focus_effective_seconds'] = 1350;
        bucket['usage_by_category'] = {
          'social': 300,
          'study': 600,
          'new_category': 900,
        };
        repository.data['usage_change_percent'] = -12;
        repository.data['focus_change_percent'] = 25;
        repository.data['daily'] = [
          {
            ...bucket,
            'label': '2026-11-01',
            'usage_seconds': 900,
            'focus_effective_seconds': 450,
          },
          {
            ...bucket,
            'label': '2026-11-02',
            'usage_seconds': 1800,
            'focus_effective_seconds': 900,
          },
        ];
        await mount(tester, repository, width);
        expect(find.text('Uso de apps vs. enfoque'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('analytics_chart_legend')),
          findsNothing,
        );
        expect(
          find.textContaining('El tiempo de uso observado fue mayor'),
          findsNothing,
        );
        expect(
          find.textContaining('El tiempo de enfoque fue mayor'),
          findsNothing,
        );
        expect(find.textContaining('sacar conclusiones'), findsNothing);
        expect(find.textContaining('bastante equilibrados'), findsNothing);
        final usageCard = find.byKey(const ValueKey('analytics_metric_usage'));
        final focusCard = find.byKey(const ValueKey('analytics_metric_focus'));
        final firstUsage = find.byKey(
          const ValueKey('analytics_bar_fill_usage_2026-11-01'),
        );
        final secondUsage = find.byKey(
          const ValueKey('analytics_bar_fill_usage_2026-11-02'),
        );
        final firstFocus = find.byKey(
          const ValueKey('analytics_bar_fill_focus_2026-11-01'),
        );
        expect(tester.getSize(firstUsage).height, 50);
        expect(tester.getSize(secondUsage).height, 100);
        expect(tester.getSize(firstFocus).height, 25);
        expect(tester.getSize(usageCard), tester.getSize(focusCard));
        expect(
          find.descendant(of: usageCard, matching: find.text('30 min 0 s')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: focusCard, matching: find.text('15 min 0 s')),
          findsOneWidget,
        );
        final firstBar = find.byKey(
          const ValueKey('analytics_bar_usage_2026-11-01'),
        );
        await tester.ensureVisible(firstBar);
        await tester.pumpAndSettle();
        expect(firstBar.hitTestable(), findsOneWidget);
        await tester.tap(firstBar);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: usageCard, matching: find.text('15 min 0 s')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: focusCard, matching: find.text('7 min 30 s')),
          findsOneWidget,
        );
        await tester.tap(firstBar);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: usageCard, matching: find.text('45 min 0 s')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: focusCard, matching: find.text('22 min 30 s')),
          findsOneWidget,
        );
        expect(
          find.byTooltip('domingo 1 de noviembre · Uso observado: 15 min 0 s'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Tiempo por categoría'));
        await tester.pump();
        expect(find.text('Categoría: new_category'), findsOneWidget);
        for (final percentage in ['17%', '33%', '50%']) {
          expect(find.text(percentage), findsOneWidget);
        }
        // Comparisons are tested in the summary (analytics_p13_test.dart).
        // Tiempos now displays simultaneous bars and no legacy detail panel.
        expect(find.text('Ver detalle de actividad'), findsNothing);
        expect(find.text('Tiempo recreativo'), findsOneWidget);
        for (final demo in ['14h 20m', '6h 20m', '+40%', '-35%']) {
          expect(find.textContaining(demo), findsNothing);
        }
        expect(repository.requests, hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'missing and observed zero stay distinct with partial coverage at $width px',
      (tester) async {
        final repository = _Reports();
        final bucket = repository.data['period'] as Map<String, dynamic>;
        bucket['usage_seconds'] = 0;
        bucket['focus_effective_seconds'] = null;
        bucket['usage_by_category'] = {'social': 0};
        bucket['usage_partial_windows'] = 1;
        repository.data['daily'] = [
          {...bucket, 'label': '2026-11-01', 'usage_seconds': null},
          {...bucket, 'label': '2026-11-02'},
        ];
        await mount(tester, repository, width);
        expect(find.text('0 s'), findsWidgets);
        expect(
          find.byTooltip('domingo 1 de noviembre · Uso observado: Sin dato'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('analytics_bar_usage_2026-11-01')),
          findsOneWidget,
        );
        expect(
          find.byTooltip('domingo 1 de noviembre · Uso observado: Sin dato'),
          findsOneWidget,
        );
        expect(
          find.byTooltip('lunes 2 de noviembre · Uso observado: 0 s'),
          findsOneWidget,
        );
        final missing = find.byKey(
          const ValueKey('analytics_bar_usage_2026-11-01'),
        );
        final zero = find.byKey(
          const ValueKey('analytics_bar_usage_2026-11-02'),
        );
        expect(tester.widget<Semantics>(missing).properties.button, isFalse);
        expect(tester.widget<Semantics>(zero).properties.button, isTrue);
        expect(
          tester
              .getSize(
                find.byKey(
                  const ValueKey('analytics_bar_fill_usage_2026-11-01'),
                ),
              )
              .height,
          0,
        );
        expect(
          tester
              .getSize(
                find.byKey(
                  const ValueKey('analytics_bar_fill_usage_2026-11-02'),
                ),
              )
              .height,
          4,
        );
        expect(
          find.byKey(const ValueKey('analytics_partial_coverage')),
          findsNothing,
        );
        expect(
          find.textContaining('Cobertura con captura completa'),
          findsNothing,
        );
        expect(
          find.textContaining('Sesiones con duración desconocida'),
          findsNothing,
        );
        expect(find.textContaining('ventanas ambiguas'), findsNothing);
        expect(find.text('Sin datos comparables'), findsNothing);
        expect(find.text('0%'), findsNothing);
        expect(find.textContaining('Porcentajes sobre'), findsNothing);
        await tester.ensureVisible(find.text('Tiempo por categoría'));
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'custom range and refresh keep calendar dates without extra requests',
    (tester) async {
      final repository = _Reports();
      await mount(tester, repository, 360);
      await tester.tap(find.byKey(const ValueKey('real_period_custom')));
      await tester.pumpAndSettle();
      final picker = find.byType(DateRangePickerDialog);
      expect(picker, findsOneWidget);
      final save = MaterialLocalizations.of(tester.element(picker))
          .saveButtonLabel;
      await tester.tap(find.text(save));
      await tester.pumpAndSettle();
      expect(repository.requests.last, (
        'week',
        DateTime(2026, 11, 1),
        DateTime(2026, 11, 1),
      ));
      await pullToRefresh(tester);
      await tester.pumpAndSettle();
      expect(repository.requests.last, repository.requests[1]);
      expect(repository.requests, hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ANA02 permission, consent, buffered data, upload and read errors stay distinct',
    (tester) async {
      final repository = _Reports()..data = reportFixture(missing: true);
      final capture = _Capture(FocusHarness(FocusServer()));
      addTearDown(capture.dispose);
      capture.emit(permission: 'denied');
      await mount(tester, repository, 320, capture: capture);
      expect(find.textContaining('Falta el permiso de uso'), findsOneWidget);
      expect(find.byKey(const ValueKey('analytics_no_usage')), findsNothing);
      expect(find.text('Sin dato'), findsWidgets);
      expect(find.text('0 s'), findsNothing);
      capture.emit(state: 'consent_required');
      await tester.pump();
      expect(find.textContaining('Falta autorizar el uso'), findsOneWidget);
      capture.emit(buffered: 1, pending: 2, uploadState: 'waiting');
      await tester.pump();
      expect(
        find.text('Hay registros pendientes de actualización.'),
        findsNothing,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.byKey(const ValueKey('analytics_upload_error')),
        findsNothing,
      );
      capture.emit(pending: 2, uploadState: 'conflict', readFailed: true);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('analytics_upload_error')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('analytics_capture_error')),
        findsOneWidget,
      );
      expect(repository.requests, hasLength(1));
      repository.data = reportFixture();
      capture.emit(confirmed: 1);
      await tester.pumpAndSettle();
      expect(repository.requests, hasLength(2));
      expect(find.byKey(const ValueKey('analytics_no_usage')), findsNothing);
      expect(
        find.byKey(const ValueKey('analytics_partial_coverage')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('analytics_metric_usage')),
          matching: find.text('15 min 0 s'),
        ),
        findsOneWidget,
      );
      capture.emit(state: 'capturing');
      await tester.pump();
      expect(find.textContaining('Eunora está observando'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('times_capture_help')));
      await tester.pumpAndSettle();
      expect(find.text('Diagnóstico de captura'), findsNothing);
      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();
      capture.emit(state: 'paused');
      await tester.pump();
      expect(find.textContaining('Captura pausada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ANA02 manual refresh waits for upload and keeps the selected date range',
    (tester) async {
      final repository = _Reports();
      final capture = _Capture(FocusHarness(FocusServer()));
      addTearDown(capture.dispose);
      capture.emit();
      await mount(tester, repository, 360, capture: capture);
      await tester.tap(find.byKey(const ValueKey('real_period_today')));
      await tester.pumpAndSettle();
      final gate = Completer<void>();
      capture.gate = gate;
      final requests = repository.requests.length;
      final refreshes = capture.refreshes;
      await pullToRefresh(tester);
      await tester.pump();
      expect(capture.refreshes, refreshes + 1);
      expect(repository.requests, hasLength(requests));
      capture.emit(confirmed: 1);
      await tester.pump();
      expect(repository.requests, hasLength(requests));
      gate.complete();
      await tester.pumpAndSettle();
      expect(repository.requests, hasLength(requests + 1));
      expect(repository.requests.last.$1, 'today');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ANA02 failed refresh retains confirmed report but never reuses it for another period',
    (tester) async {
      final repository = _Reports();
      await mount(tester, repository, 320);
      repository.fail = true;
      await pullToRefresh(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('últimos datos confirmados'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('analytics_metric_usage')),
          matching: find.text('15 min 0 s'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('real_period_month')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No pudimos cargar las estadísticas'),
        findsOneWidget,
      );
      expect(find.text('15 min 0 s'), findsNothing);
      expect(find.byKey(const ValueKey('analytics_updated_at')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ANA02 recreational filter uses the BE-9 categories without changing the report',
    (tester) async {
      final repository = _Reports();
      final bucket = repository.data['period'] as Map<String, dynamic>;
      bucket['usage_seconds'] = 1000;
      bucket['usage_by_category'] = {
        'social': 100,
        'video': 200,
        'entertainment': 300,
        'communication': 400,
      };
      repository.data['daily'] = [bucket];
      await mount(tester, repository, 320);
      final filter = find.byKey(
        const ValueKey('analytics_recreational_filter'),
      );
      await tester.ensureVisible(filter);
      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(find.text('Pantalla recreativa vs. enfoque'), findsOneWidget);
      expect(
        find.byTooltip(
          'domingo 1 de noviembre · Uso recreativo observado: 10 min 0 s',
        ),
        findsOneWidget,
      );
      expect(find.text('Comunicación'), findsOneWidget);
      expect(repository.requests, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'today uses local DST hours and complete recreational breakdowns',
    (tester) async {
      final repository = _Reports();
      final bucket = repository.data['period'] as Map<String, dynamic>;
      bucket['usage_seconds'] = 900;
      bucket['usage_by_category'] = {'social': 300, 'study': 600};
      repository.data['hourly'] = [
        {
          ...bucket,
          'start': '2026-11-01T05:00:00Z', // 01:00 EDT
          'usage_seconds': 300,
          'usage_by_category': {'social': 100, 'study': 200},
        },
        {
          ...bucket,
          'start': '2026-11-01T06:00:00Z', // 01:00 EST
          'usage_seconds': 600,
          'usage_by_category': {'social': 200, 'study': 400},
        },
      ];
      await mount(tester, repository, 360);
      await tester.tap(find.byKey(const ValueKey('real_period_today')));
      await tester.pumpAndSettle();
      expect(
        find.byTooltip('entre 00:00 y 04:00 · Uso observado: 15 min 0 s'),
        findsOneWidget,
      );
      final filter = find.byKey(
        const ValueKey('analytics_recreational_filter'),
      );
      await tester.ensureVisible(filter);
      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(
        find.byTooltip(
          'entre 00:00 y 04:00 · Uso recreativo observado: 5 min 0 s',
        ),
        findsOneWidget,
      );
      final hours = (repository.data['hourly'] as List)
          .cast<Map<String, dynamic>>();
      repository.data = {
        ...repository.data,
        'hourly': [
          hours.first,
          {
            ...hours.last,
            'usage_by_category': {'social': 200},
          },
        ],
      };
      final requests = repository.requests.length;
      await pullToRefresh(tester);
      await tester.pumpAndSettle();
      expect(repository.requests, hasLength(requests + 1));
      expect(repository.requests.last.$1, 'today');
      expect(
        find.byTooltip(
          'entre 00:00 y 04:00 · Uso recreativo observado: Sin dato',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('no records gives an honest empty chart', (tester) async {
    final repository = _Reports()..data = reportFixture(missing: true);
    await mount(tester, repository, 320);
    expect(find.text('Sin dato'), findsWidgets);
    expect(
      find.textContaining('No hay uso observado confirmado'),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('analytics_updated_at')), findsNothing);
    expect(
      find.text('Aún no hay información suficiente para mostrar este período.'),
      findsOneWidget,
    );
    expect(
      find.text('Aún no hay uso registrado por categoría.'),
      findsOneWidget,
    );
    expect(find.text('0%'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'month aggregates all 31 days into five weeks without overflow and preserves period',
    (tester) async {
      final repository = _Reports();
      final bucket = repository.data['period'] as Map<String, dynamic>;
      repository.data['start_date'] = '2026-10-01';
      repository.data['end_date'] = '2026-10-31';
      repository.data['daily'] = [
        for (var day = 1; day <= 31; day++)
          {...bucket, 'label': '2026-10-${day.toString().padLeft(2, '0')}'},
      ];
      await mount(tester, repository, 320);
      await tester.tap(find.byKey(const ValueKey('real_period_month')));
      await tester.pumpAndSettle();
      expect(repository.requests.last.$1, 'month');
      expect(find.text('Semana\n5'), findsOneWidget);
      expect(find.text('Semana\n6'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('analytics_metric_usage')),
          matching: find.text('45 min 0 s'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('analytics_bar_usage_2026-10-29')),
        findsOneWidget,
      );
      await pullToRefresh(tester);
      await tester.pumpAndSettle();
      expect(repository.requests.last.$1, 'month');
      expect(repository.requests, hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );
}
