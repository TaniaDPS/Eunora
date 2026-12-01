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

  testWidgets('03.4 muestra todos los patrones disponibles', (tester) async {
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

    for (final id in [
      'best-focus-hours',
      'rest',
      'mood',
      'meditation',
      'social',
    ]) {
      expect(find.byKey(ValueKey('patterns_card_$id')), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('03.4 filtra por Foco, Bienestar y Hábitos', (tester) async {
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

    await tester.tap(find.byKey(const ValueKey('patterns_filter_foco')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('patterns_card_best-focus-hours')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('patterns_card_social')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('patterns_filter_bienestar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('patterns_card_rest')), findsOneWidget);
    expect(find.byKey(const ValueKey('patterns_card_mood')), findsOneWidget);
    expect(find.byKey(const ValueKey('patterns_card_social')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('patterns_card_meditation')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('patterns_filter_hábitos')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('patterns_card_meditation')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('patterns_card_best-focus-hours')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tocar un patrón abre su detalle', (tester) async {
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

    await tester.tap(find.byKey(const ValueKey('patterns_card_social')));
    await tester.pumpAndSettle();

    expect(find.text('Uso de redes y ánimo registrado'), findsWidgets);
    expect(
      find.textContaining('no demuestra que una actividad cause'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
