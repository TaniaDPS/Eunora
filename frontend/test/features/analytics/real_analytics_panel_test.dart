import 'package:eunora/features/analytics/domain/analytics_report.dart';
import 'package:eunora/features/analytics/pages/analytics_times_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/analytics_p13_test.dart' show reportFixture;

class _Reports implements AnalyticsHistoryRepository {
  Map<String, dynamic> data = reportFixture();
  final requests = <(String, DateTime?, DateTime?)>[];

  @override
  Future<AnalyticsReportData> loadReport({
    String period = 'week',
    DateTime? start,
    DateTime? end,
  }) async {
    requests.add((period, start, end));
    return AnalyticsReportData(data);
  }
}

void main() {
  Future<void> mount(
    WidgetTester tester,
    _Reports repository,
    double width,
  ) async {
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
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 360.0]) {
    testWidgets(
      'API chart uses daily seconds, categories and real comparisons at $width px',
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
        expect(find.text('Uso observado vs. enfoque'), findsOneWidget);
        expect(find.text('45 min 0 s'), findsOneWidget);
        expect(find.text('22 min 30 s'), findsOneWidget);
        expect(
          tester
              .getSize(
                find.byKey(
                  const ValueKey('analytics_usage_seconds_2026-11-01'),
                ),
              )
              .height,
          48,
        );
        expect(
          tester
              .getSize(
                find.byKey(
                  const ValueKey('analytics_usage_seconds_2026-11-02'),
                ),
              )
              .height,
          96,
        );
        expect(
          tester
              .getSize(
                find.byKey(
                  const ValueKey(
                    'analytics_focus_effective_seconds_2026-11-01',
                  ),
                ),
              )
              .height,
          24,
        );
        expect(
          find.byTooltip('2026-11-01 · Uso observado: 15 min 0 s'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Tiempo por categoría'));
        await tester.pump();
        expect(find.text('Categoría: new_category'), findsOneWidget);
        for (final percentage in ['17%', '33%', '50%', '+25%', '-12%']) {
          expect(find.text(percentage), findsOneWidget);
        }
        expect(
          find.text('Comparado con el periodo anterior de igual duración'),
          findsOneWidget,
        );
        expect(find.text('Tiempo recreativo'), findsNothing);
        expect(find.text('Menos tiempo en redes'), findsNothing);
        expect(find.text('Uso más equilibrado'), findsNothing);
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
        expect(find.text('Sin dato'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('analytics_usage_seconds_2026-11-01')),
          findsNothing,
        );
        expect(
          find.byTooltip('2026-11-01 · Uso observado: Sin dato'),
          findsOneWidget,
        );
        expect(
          find.byTooltip('2026-11-02 · Uso observado: 0 s'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('analytics_partial_coverage')),
          findsOneWidget,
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
        expect(find.text('Sin datos comparables'), findsNWidgets(2));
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
      await tester.tap(find.text('Actualizar'));
      await tester.pumpAndSettle();
      expect(repository.requests.last, repository.requests[1]);
      expect(repository.requests, hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('no records gives an honest empty chart', (tester) async {
    final repository = _Reports()..data = reportFixture(missing: true);
    await mount(tester, repository, 320);
    expect(find.text('Sin dato'), findsNWidgets(2));
    expect(
      find.textContaining('No hay uso observado confirmado'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('analytics_updated_at')), findsOneWidget);
    expect(find.textContaining('Aún no hay registros diarios'), findsOneWidget);
    expect(
      find.text('Aún no hay uso registrado por categoría.'),
      findsOneWidget,
    );
    expect(find.text('0%'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'month renders all 31 days without overflow and refresh preserves period',
    (tester) async {
      final repository = _Reports();
      final bucket = repository.data['period'] as Map<String, dynamic>;
      repository.data['daily'] = [
        for (var day = 1; day <= 31; day++)
          {...bucket, 'label': '2026-10-${day.toString().padLeft(2, '0')}'},
      ];
      await mount(tester, repository, 320);
      await tester.tap(find.byKey(const ValueKey('real_period_month')));
      await tester.pumpAndSettle();
      expect(repository.requests.last.$1, 'month');
      expect(
        find.byKey(const ValueKey('analytics_usage_seconds_2026-10-31')),
        findsOneWidget,
      );
      await tester.tap(find.text('Actualizar'));
      await tester.pumpAndSettle();
      expect(repository.requests.last.$1, 'month');
      expect(repository.requests, hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );
}
