import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/features/wellbeing/pages/wellbeing_history_page.dart';
import 'package:eunora/features/wellbeing/widgets/wellbeing_entry_card.dart';
import 'package:eunora/features/wellbeing/wellbeing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FixedCalendarStore extends MoodEnergyStore {
  _FixedCalendarStore(this.now);
  final DateTime now;

  @override
  DateTime get calendarNow => now;
}

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('ANA03 wellbeing caption follows the local calendar', (
    tester,
  ) async {
    viewport(tester, const Size(320, 800));
    final store = _FixedCalendarStore(DateTime(2026, 12, 7));
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsWellbeingPage(
          repository: EmptyWellbeingRepository(),
          moodEnergyStore: store,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final caption = find.byKey(const ValueKey('wellbeing_period_caption'));
    Finder label(String text) =>
        find.descendant(of: caption, matching: find.text(text));
    expect(label('7 al 13 de diciembre de 2026'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Estado de ánimo esta semana')).dx,
      closeTo(tester.getCenter(caption).dx, .1),
    );
    await tester.tap(find.byKey(const ValueKey('wellbeing_period_0')));
    await tester.pumpAndSettle();
    expect(label('7 de diciembre de 2026'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('wellbeing_period_2')));
    await tester.pumpAndSettle();
    expect(label('Diciembre de 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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

  testWidgets('Ver historial está junto al gráfico y abre el historial', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    final store = MoodEnergyStore();
    await store.save(mood: 4, energy: 3, note: 'Mi registro');
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsWellbeingPage(
          repository: MoodEnergyWellbeingRepository(
            base: DemoWellbeingRepository(),
            store: store,
          ),
          moodEnergyStore: store,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final link = find.byKey(const ValueKey('wellbeing_manage'));
    final chart = find.byKey(const ValueKey('wellbeing_chart'));
    expect(find.text('Ver historial'), findsOneWidget);
    expect(find.text('Gestionar registros'), findsNothing);
    expect(find.textContaining('Zona:'), findsNothing);
    expect(
      tester.getTopLeft(link).dy,
      greaterThan(tester.getTopLeft(chart).dy),
    );
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.byType(WellbeingHistoryPage), findsOneWidget);
    expect(find.text('Mi registro'), findsOneWidget);
    final card = find.byType(WellbeingEntryCard);
    expect(card, findsOneWidget);
    final surface = tester.widget<Container>(
      find.descendant(of: card, matching: find.byType(Container)).first,
    );
    expect((surface.decoration! as BoxDecoration).color, EunoraTokens.purple50);
    final mood = tester.widget<Image>(
      find.descendant(of: card, matching: find.byType(Image)).last,
    );
    expect(mood.color, EunoraTokens.pink600);
    expect(mood.colorBlendMode, BlendMode.srcIn);
    expect(
      find.descendant(of: card, matching: find.byType(VerticalDivider)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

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
    for (final level in [1, 3, 5]) {
      expect(
        find.byKey(ValueKey('wellbeing_mood_axis_$level')),
        findsOneWidget,
      );
    }
    for (final level in [2, 4]) {
      expect(find.byKey(ValueKey('wellbeing_mood_axis_$level')), findsNothing);
    }
    expect(find.text('L'), findsOneWidget);
    expect(find.text('D'), findsOneWidget);
    final plot = tester.getRect(find.byKey(const ValueKey('wellbeing_plot')));
    for (final level in [1, 3, 5]) {
      final icon = tester.getRect(
        find.byKey(ValueKey('wellbeing_mood_axis_$level')),
      );
      final expectedY =
          plot.top +
          icon.height / 2 +
          (5 - level) * (plot.height - icon.height) / 4;
      expect(icon.center.dy, closeTo(expectedY, 0.01));
    }
    for (final (index, day) in ['L', 'M', 'X', 'J', 'V', 'S', 'D'].indexed) {
      final label = tester.getCenter(find.text(day));
      expect(label.dx, closeTo(plot.left + plot.width * (index + .5) / 7, .1));
    }

    await tester.tap(find.byKey(const ValueKey('wellbeing_period_2')));
    await tester.pumpAndSettle();

    expect(find.text('Estado de ánimo este mes'), findsOneWidget);
    expect(find.text('Semana\n1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ANA03 energía y ánimo dibujan los valores registrados', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    final store = _FixedCalendarStore(DateTime(2026, 12, 9, 18));
    addTearDown(store.dispose);
    await store.save(mood: 5, energy: 1, recordedAt: DateTime(2026, 12, 7, 9));
    await store.save(mood: 3, energy: 1, recordedAt: DateTime(2026, 12, 7, 12));
    await store.save(mood: 1, energy: 5, recordedAt: DateTime(2026, 12, 9, 10));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsWellbeingPage(
          repository: MoodEnergyWellbeingRepository(
            base: EmptyWellbeingRepository(),
            store: store,
          ),
          moodEnergyStore: store,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify the actual values supplied to the painter, not just its colors.
    List<double?> plottedValues() {
      final dynamic painter = tester
          .widget<CustomPaint>(find.byKey(const ValueKey('wellbeing_plot')))
          .painter!;
      final buckets = painter.buckets as Iterable;
      return buckets.map<double?>((dynamic b) => b.value as double?).toList();
    }

    expect(plottedValues(), [4.0, null, 1.0, null, null, null, null]);
    final energy = find.byKey(const ValueKey('wellbeing_metric_energy'));
    await tester.ensureVisible(energy);
    await tester.tap(energy);
    await tester.pumpAndSettle();
    expect(plottedValues(), [1.0, null, 5.0, null, null, null, null]);
    final mood = find.byKey(const ValueKey('wellbeing_metric_mood'));
    await tester.ensureVisible(mood);
    await tester.tap(mood);
    await tester.pumpAndSettle();
    expect(plottedValues(), [4.0, null, 1.0, null, null, null, null]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BIE01 energía usa niveles de batería en lugar de caras', (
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
    final chart = find.byKey(const ValueKey('wellbeing_chart'));
    expect(
      find.descendant(
        of: chart,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is AssetImage &&
              (widget.image as AssetImage).assetName.contains('/emotions/'),
        ),
      ),
      findsNWidgets(3),
    );
    await tester.tap(find.byKey(const ValueKey('wellbeing_metric_energy')));
    await tester.pumpAndSettle();
    expect(find.text('Nivel de energía esta semana'), findsOneWidget);
    expect(
      find.descendant(
        of: chart,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is AssetImage &&
              (widget.image as AssetImage).assetName.contains('/emotions/'),
        ),
      ),
      findsNothing,
    );
    for (final level in [1, 3, 5]) {
      expect(
        find.byKey(ValueKey('wellbeing_energy_axis_$level')),
        findsOneWidget,
      );
    }
    await tester.tap(find.byKey(const ValueKey('wellbeing_metric_mood')));
    await tester.pumpAndSettle();
    expect(find.text('Estado de ánimo esta semana'), findsOneWidget);
    expect(find.byKey(const ValueKey('wellbeing_energy_axis_5')), findsNothing);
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

    await tester.ensureVisible(
      find.byKey(const ValueKey('wellbeing_view_all')),
    );
    await tester.tap(find.byKey(const ValueKey('wellbeing_view_all')));
    await tester.pumpAndSettle();

    expect(find.byType(EunoraAnalyticsPatternsPage), findsOneWidget);
    expect(find.byKey(const ValueKey('patterns_page_title')), findsOneWidget);
    expect(find.byKey(const ValueKey('patterns_card_social')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (year, month, count) in [
    (2026, 2, 4),
    (2028, 2, 5),
    (2026, 12, 5),
  ]) {
    testWidgets('empty month $year-$month shows $count wellbeing weeks', (
      tester,
    ) async {
      viewport(tester, const Size(320, 800));
      final store = _FixedCalendarStore(DateTime(year, month, 15));
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsWellbeingPage(
            repository: EmptyWellbeingRepository(),
            moodEnergyStore: store,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wellbeing_period_2')));
      await tester.pumpAndSettle();
      for (var week = 1; week <= count; week++) {
        expect(find.text('Semana\n$week'), findsOneWidget);
      }
      expect(find.text('Semana\n${count + 1}'), findsNothing);
      expect(find.byKey(const ValueKey('wellbeing_plot')), findsOneWidget);
      expect(find.text('Sin registros para este período.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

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
