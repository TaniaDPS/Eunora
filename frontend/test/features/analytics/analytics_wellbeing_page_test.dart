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

  test('Analítica calcula los cinco patrones desde los registros', () async {
    final events = await DemoWellbeingRepository().loadRecords();
    expect(events.where((event) => event.recordedAt == null), hasLength(14));
    expect(events.where((event) => event.recordedAt != null), hasLength(6));
    expect(events.any((event) => event.mood != null), isTrue);

    final patterns = WellbeingAnalysis(events).patterns(events);
    expect(
      patterns.map((pattern) => pattern.id),
      containsAll(['best-focus-hours', 'rest', 'mood', 'meditation', 'social']),
    );
    expect(patterns, hasLength(5));
    expect(patterns.last.title, 'Uso de redes y ánimo registrado');
    expect(WellbeingAnalysis([]).patterns([]), isEmpty);
    expect(WellbeingAnalysis.mean([null, null]), isNull);
  });

  for (final size in [
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets('03.3 sin desbordes $size, pestañas fijas y gráfico dinámico', (
      tester,
    ) async {
      viewport(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsWellbeingPage(
            repository: DemoWellbeingRepository(),
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bienestar y patrones'), findsOneWidget);
      expect(find.byKey(const ValueKey('wellbeing_chart')), findsOneWidget);

      final tab = find.byKey(const ValueKey('wellbeing_tab_bienestar'));
      final before = tester.getTopLeft(tab).dy;

      await tester.drag(
        find.byKey(const ValueKey('wellbeing_scroll')),
        const Offset(0, -350),
      );
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(tab).dy, before);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('03.3 muestra los cinco patrones sin ocultar ninguno', (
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

    for (final id in [
      'best-focus-hours',
      'rest',
      'mood',
      'meditation',
      'social',
    ]) {
      expect(find.byKey(ValueKey('wellbeing_pattern_$id')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('wellbeing_view_all')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '03.3 los patrones no cambian al alternar ánimo, energía o período',
    (tester) async {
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

      final socialPattern = find.byKey(
        const ValueKey('wellbeing_pattern_social'),
      );
      expect(socialPattern, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('wellbeing_metric_energy')));
      await tester.pumpAndSettle();
      expect(socialPattern, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('wellbeing_period_0')));
      await tester.pumpAndSettle();
      expect(socialPattern, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('wellbeing_period_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wellbeing_metric_mood')));
      await tester.pumpAndSettle();
      expect(socialPattern, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Hoy muestra los registros individuales, no el gráfico horario', (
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

    await tester.tap(find.byKey(const ValueKey('wellbeing_period_0')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('wellbeing_today_entries')),
      findsOneWidget,
    );
    expect(find.text('Registros de hoy'), findsOneWidget);
    expect(find.byKey(const ValueKey('wellbeing_chart')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Esta semana muestra siete días y Este mes muestra semanas', (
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

    expect(find.text('Estado de ánimo esta semana'), findsOneWidget);
    expect(find.text('L'), findsOneWidget);
    expect(find.text('D'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('wellbeing_period_2')));
    await tester.pumpAndSettle();

    expect(find.text('Estado de ánimo este mes'), findsOneWidget);
    expect(find.text('S1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ver todos abre la pantalla 03.4 de patrones', (tester) async {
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

    await tester.tap(find.byKey(const ValueKey('wellbeing_view_all')));
    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsPatternsPage), findsOneWidget);
    expect(find.byKey(const ValueKey('patterns_page_title')), findsOneWidget);
    expect(find.byKey(const ValueKey('patterns_card_social')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('03.3 empty no muestra indicadores artificiales', (tester) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsWellbeingPage(
          repository: EmptyWellbeingRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sin registros para este período.'), findsOneWidget);
    expect(find.textContaining('registros suficientes'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('wellbeing_pattern_best-focus-hours')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
