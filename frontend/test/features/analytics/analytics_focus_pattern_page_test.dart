import 'package:eunora/features/wellbeing/wellbeing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  const focusPattern = WellbeingPattern(
    'best-focus-hours',
    'Horario de mayor foco',
    'Patrón de enfoque detectado.',
    'assets/icons/features/clock.png',
    WellbeingPatternCategory.focus,
  );

  test(
    'El horario de mayor foco se calcula desde minutos y horas reales',
    () async {
      final records = await DemoWellbeingRepository().loadRecords();
      final result = FocusHoursInsight.fromRecords(records);

      expect(result, isNotNull);
      expect(result!.bestHour, 9);
      expect(result.daysWithFocus, 14);
      expect(result.minutesForHour(9), greaterThan(result.minutesForHour(15)));
      expect(result.displayHours, [7, 8, 9, 10, 11]);
      expect(FocusHoursInsight.fromRecords([]), isNull);

      expect(
        FocusHoursInsight.fromRecords([
          WellbeingRecord(
            day: DateTime(2026, 10, 1),
            focusMinutes: 60,
            focusStartHour: 10,
          ),
        ]),
        isNull,
      );
    },
  );

  test(
    'ANA04 confirmed hours require four different days and a unique maximum',
    () {
      final records = [
        for (var day = 1; day <= 4; day++)
          WellbeingRecord(
            day: DateTime(2026, 12, day),
            focusSecondsByHour: const {9: 90, 15: 30},
          ),
      ];
      expect(FocusHoursInsight.fromRecords(records.take(3).toList()), isNull);
      expect(
        FocusHoursInsight.fromRecords(List.filled(4, records.first)),
        isNull,
      );
      final insight = FocusHoursInsight.fromRecords(records)!;
      expect(insight.bestHour, 9);
      expect(insight.minutesForHour(9), 6);
      expect(insight.minutesForHour(15), 2);
      expect(insight.daysWithFocus, 4);
      expect(
        WellbeingAnalysis(records).patterns(records).single.id,
        'best-focus-hours',
      );
      final ties = [
        for (var day = 1; day <= 4; day++)
          WellbeingRecord(
            day: DateTime(2026, 12, day),
            focusSecondsByHour: const {9: 90, 15: 90},
          ),
      ];
      expect(FocusHoursInsight.fromRecords(ties), isNull);
      expect(WellbeingAnalysis(ties).patterns(ties), isEmpty);
    },
  );

  test('ANA04 identical social usage cannot form a lower usage group', () {
    final records = [
      for (var day = 1; day <= 6; day++)
        WellbeingRecord(
          day: DateTime(2026, 12, day),
          socialMinutes: 30,
          mood: day <= 3 ? 5 : 1,
        ),
    ];
    expect(WellbeingAnalysis(records).patterns(records), isEmpty);
  });

  for (final size in [
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets('03.5 detalle de foco mantiene nav y evita desbordes $size', (
      tester,
    ) async {
      viewport(tester, size);

      final records = await DemoWellbeingRepository().loadRecords();

      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsFocusPatternPage(
            records: records,
            pattern: focusPattern,
            onTabSelected: (_) {},
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('focus_pattern_title')), findsOneWidget);

      expect(
        find.byKey(const ValueKey('focus_pattern_insight')),
        findsOneWidget,
      );

      expect(find.byKey(const ValueKey('focus_pattern_chart')), findsOneWidget);

      expect(find.byKey(const ValueKey('focus_pattern_bar_2')), findsOneWidget);

      expect(find.text('09'), findsOneWidget);

      expect(find.byKey(const ValueKey('nav_tab_2')), findsOneWidget);

      await tester.drag(
        find.byKey(const ValueKey('focus_pattern_scroll')),
        const Offset(0, -300),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('nav_tab_2')), findsOneWidget);

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('03.5 sin registros no muestra tendencias inventadas', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsFocusPatternPage(
          records: const [],
          pattern: focusPattern,
          onTabSelected: (_) {},
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('focus_pattern_empty')), findsOneWidget);

    expect(find.byKey(const ValueKey('focus_pattern_chart')), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('03.4 abre 03.5 al tocar horario de mayor foco y vuelve', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsPatternsPage(
          repository: DemoWellbeingRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );

    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('patterns_card_best-focus-hours')),
    );

    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsFocusPatternPage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('focus_pattern_back')));

    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsPatternsPage), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('03.3 también abre el detalle desde la tarjeta de foco', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsWellbeingPage(
          repository: DemoWellbeingRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );

    await tester.pumpAndSettle();

    final focusCard = find.byKey(
      const ValueKey('wellbeing_pattern_best-focus-hours'),
    );

    await tester.ensureVisible(focusCard);
    await tester.pumpAndSettle();

    await tester.tap(focusCard);
    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsFocusPatternPage), findsOneWidget);

    expect(tester.takeException(), isNull);
  });
}
