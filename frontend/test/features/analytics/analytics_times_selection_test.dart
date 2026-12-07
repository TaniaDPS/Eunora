import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/core/usage/usage_capture_controller.dart';
import 'package:eunora/features/analytics/domain/analytics_report.dart';
import 'package:eunora/features/analytics/widgets/real_analytics_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/analytics_p13_test.dart' show reportFixture;
import '../../core/api_focus_sessions_test.dart' show FocusHarness, FocusServer;
import '../../core/usage_capture_test.dart' show UsagePlatform;

class _History implements AnalyticsHistoryRepository {
  final data = reportFixture();

  _History() {
    final bucket = data['period'] as Map<String, dynamic>;
    bucket['usage_seconds'] = 900;
    bucket['focus_effective_seconds'] = 1200;
    data['daily'] = [
      {
        ...bucket,
        'label': '2026-11-01',
        'usage_seconds': 300,
        'focus_effective_seconds': 480,
      },
      {
        ...bucket,
        'label': '2026-11-02',
        'usage_seconds': 600,
        'focus_effective_seconds': 720,
      },
    ];
  }

  @override
  Future<AnalyticsReportData> loadReport({
    String period = 'week',
    DateTime? start,
    DateTime? end,
  }) async => AnalyticsReportData(data);
}

class _Capture extends UsageCaptureController {
  _Capture(FocusHarness harness)
    : super(
        settings: ApiSettings(harness.api),
        focus: harness.sessions,
        platform: UsagePlatform(),
      );

  @override
  Future<void> refreshForAnalytics() async {}

  void emit(String state, {bool paused = false}) {
    snapshot = {
      'permission': 'granted',
      'state': state,
      'running': state == 'capturing',
      'paused': paused,
      'general_authorized': state != 'consent_required',
      'general_available': true,
    };
    notifyListeners();
  }
}

void main() {
  final usage = find.byKey(const ValueKey('analytics_metric_usage'));
  final focus = find.byKey(const ValueKey('analytics_metric_focus'));
  final usageFirst = find.byKey(
    const ValueKey('analytics_bar_usage_2026-11-01'),
  );
  final focusFirst = find.byKey(
    const ValueKey('analytics_bar_focus_2026-11-01'),
  );
  final usageLast = find.byKey(
    const ValueKey('analytics_bar_usage_2026-11-02'),
  );
  final focusLast = find.byKey(
    const ValueKey('analytics_bar_focus_2026-11-02'),
  );
  final banner = find.byKey(const ValueKey('analytics_capture_paused'));

  bool selected(WidgetTester tester, Finder finder) =>
      tester.widget<Semantics>(finder).properties.selected == true;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> mount(
    WidgetTester tester,
    GlobalKey<RealAnalyticsPanelState> key,
    _History history, {
    double width = 360,
    double scale = 1,
    UsageCaptureController? capture,
  }) async {
    tester.view.physicalSize = Size(width, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: RealAnalyticsPanel(
                  key: key,
                  repository: history,
                  usageCapture: capture,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 360.0]) {
    testWidgets('equal cards and shared toggle at $width px', (tester) async {
      final key = GlobalKey<RealAnalyticsPanelState>();
      await mount(tester, key, _History(), width: width);
      expect(tester.getSize(usage), tester.getSize(focus));
      expect(selected(tester, usage), isTrue);
      expect(selected(tester, usageLast), isTrue);

      await tap(tester, usageFirst);
      expect(selected(tester, usageFirst), isTrue);
      expect(selected(tester, usageLast), isFalse);
      expect(
        find.descendant(of: usage, matching: find.text('5 min 0 s')),
        findsOneWidget,
      );

      await tap(tester, focus);
      expect(selected(tester, focusFirst), isTrue);
      expect(selected(tester, focus), isTrue);
      expect(selected(tester, usage), isFalse);
      expect(
        find.descendant(of: focus, matching: find.text('8 min 0 s')),
        findsOneWidget,
      );
      expect(tester.getSize(usage), tester.getSize(focus));

      await tap(tester, focusFirst);
      expect(selected(tester, focus), isFalse);
      expect(selected(tester, usage), isFalse);
      expect(selected(tester, focusFirst), isFalse);
      expect(
        find.descendant(of: usage, matching: find.text('15 min 0 s')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: focus, matching: find.text('20 min 0 s')),
        findsOneWidget,
      );

      await key.currentState!.refresh();
      await tester.pumpAndSettle();
      expect(selected(tester, usage), isFalse);
      expect(selected(tester, focus), isFalse);
      await tap(tester, focus);
      expect(selected(tester, focusLast), isTrue);
      await tap(tester, focus);
      expect(selected(tester, focusLast), isFalse);
      expect(selected(tester, focus), isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('missing metric is not selected as a fabricated observation', (
    tester,
  ) async {
    final history = _History();
    final days = history.data['daily'] as List;
    days.last['focus_effective_seconds'] = null;
    await mount(tester, GlobalKey<RealAnalyticsPanelState>(), history);
    expect(selected(tester, usageLast), isTrue);
    await tap(tester, focus);
    expect(selected(tester, focusFirst), isTrue);
    expect(selected(tester, focusLast), isFalse);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 360.0, 400.0]) {
    testWidgets('full month chart has no overflow at $width px', (
      tester,
    ) async {
      final history = _History();
      final bucket = history.data['period'] as Map<String, dynamic>;
      history.data['start_date'] = '2026-12-01';
      history.data['end_date'] = '2026-12-06';
      history.data['daily'] = [
        for (var day = 1; day <= 6; day++)
          {
            ...bucket,
            'label': '2026-12-${day.toString().padLeft(2, '0')}',
            'usage_seconds': day >= 5 ? 300 * day : null,
            'focus_effective_seconds': day == 6 ? 180 : null,
          },
      ];
      final key = GlobalKey<RealAnalyticsPanelState>();
      await mount(tester, key, history, width: width, scale: 1.3);
      await tap(tester, find.byKey(const ValueKey('real_period_month')));
      expect(tester.takeException(), isNull);
      final last = find.byKey(const ValueKey('analytics_bar_usage_2026-12-29'));
      expect(last, findsOneWidget);
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      expect(find.text('Semana\n5'), findsOneWidget);
      expect(find.text('Semana\n6'), findsNothing);
      expect(
        find.descendant(of: usage, matching: find.text('55 min 0 s')),
        findsOneWidget,
      );
      final first = find.byKey(
        const ValueKey('analytics_bar_usage_2026-12-01'),
      );
      expect(selected(tester, first), isTrue);
      expect(tester.widget<Semantics>(last).properties.button, isFalse);
      expect(selected(tester, last), isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (year, count) in [(2026, 4), (2028, 5)]) {
    testWidgets('empty February $year keeps $count weeks visible', (
      tester,
    ) async {
      final history = _History();
      history.data['start_date'] = '$year-02-01';
      history.data['end_date'] = '$year-02-01';
      history.data['daily'] = <Map<String, dynamic>>[];
      final period = history.data['period'] as Map<String, dynamic>;
      period['usage_seconds'] = null;
      period['focus_effective_seconds'] = null;
      await mount(tester, GlobalKey<RealAnalyticsPanelState>(), history);
      await tap(tester, find.byKey(const ValueKey('real_period_month')));
      for (var week = 1; week <= count; week++) {
        expect(find.text('Semana\n$week'), findsOneWidget);
        final day = (1 + (week - 1) * 7).toString().padLeft(2, '0');
        final bar = find.byKey(ValueKey('analytics_bar_usage_$year-02-$day'));
        expect(tester.widget<Semantics>(bar).properties.button, isFalse);
      }
      expect(find.text('Semana\n${count + 1}'), findsNothing);
      expect(
        find.text(
          'Aún no hay información suficiente para mostrar este período.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('only the selected bar receives a colored outline', (
    tester,
  ) async {
    await mount(tester, GlobalKey<RealAnalyticsPanelState>(), _History());
    BoxDecoration decoration(String metric, String day) =>
        tester
                .widget<AnimatedContainer>(
                  find.byKey(ValueKey('analytics_bar_fill_${metric}_$day')),
                )
                .decoration!
            as BoxDecoration;
    const date = '2026-11-02';
    expect(decoration('usage', date).color, EunoraTokens.blue500);
    expect(
      (decoration('usage', date).border! as Border).top.color,
      EunoraTokens.blue700,
    );
    expect(decoration('focus', date).border, isNull);
    final before = tester.getSize(
      find.byKey(const ValueKey('analytics_bar_fill_focus_2026-11-02')),
    );
    await tap(tester, focusLast);
    expect(decoration('usage', date).border, isNull);
    expect(decoration('focus', date).color, EunoraTokens.teal500);
    expect(
      (decoration('focus', date).border! as Border).top.color,
      EunoraTokens.teal700,
    );
    expect(
      tester.getSize(
        find.byKey(const ValueKey('analytics_bar_fill_focus_2026-11-02')),
      ),
      before,
    );
    await tap(tester, focusLast);
    expect(decoration('focus', date).border, isNull);
    expect(selected(tester, focusLast), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pause banner preserves history, refresh and consent controls', (
    tester,
  ) async {
    final capture = _Capture(FocusHarness(FocusServer()));
    addTearDown(capture.dispose);
    capture.emit('capturing');
    final key = GlobalKey<RealAnalyticsPanelState>();
    await mount(
      tester,
      key,
      _History(),
      width: 320,
      scale: 1.3,
      capture: capture,
    );
    expect(banner, findsNothing);
    capture.emit('paused', paused: true);
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);
    expect(find.text('Captura pausada'), findsOneWidget);
    expect(
      find.textContaining('Tus datos anteriores se conservan'),
      findsOneWidget,
    );
    expect(find.textContaining('Perfil > Datos y privacidad'), findsOneWidget);
    // Pausing capture preserves the selected day and its historical values.
    expect(selected(tester, usageLast), isTrue);
    expect(
      find.descendant(of: usage, matching: find.text('10 min 0 s')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: focus, matching: find.text('12 min 0 s')),
      findsOneWidget,
    );
    expect(tester.getSize(usage), tester.getSize(focus));

    // The period total now appears in the cards after deselecting the day,
    // not in a duplicated chart legend.
    await tap(tester, usage);
    expect(selected(tester, usageLast), isFalse);
    expect(
      find.descendant(of: usage, matching: find.text('15 min 0 s')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: focus, matching: find.text('20 min 0 s')),
      findsOneWidget,
    );
    await key.currentState!.refresh();
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);
    expect(selected(tester, usageLast), isFalse);
    expect(
      find.descendant(of: usage, matching: find.text('15 min 0 s')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: focus, matching: find.text('20 min 0 s')),
      findsOneWidget,
    );
    capture.emit('consent_required', paused: true);
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(find.textContaining('Falta autorizar'), findsOneWidget);
    capture.emit('capturing');
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
