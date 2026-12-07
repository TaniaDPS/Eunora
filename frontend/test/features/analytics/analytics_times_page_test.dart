import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/analytics/analytics.dart';

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  for (final size in [
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets('03.2 muestra diseño semanal sin desbordamientos $size', (
      tester,
    ) async {
      viewport(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsTimesPage(isDemo: true, onTabSelected: (_) {}),
        ),
      );
      await tester.pump();
      expect(find.text('Tiempo y enfoque'), findsOneWidget);
      expect(find.text('Pantalla recreativa vs. enfoque'), findsOneWidget);
      expect(find.byKey(const ValueKey('times_chart')), findsOneWidget);
      expect(
        tester.getBottomRight(find.byKey(const ValueKey('times_filter'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('times_period_0'))).dy,
        ),
      );
      expect(find.text('Semana de ejemplo'), findsOneWidget);
      expect(find.text('Pequeños cambios, grandes resultados.'), findsNothing);
      expect(find.byKey(const ValueKey('nav_tab_2')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('03.2 en modo vacío no muestra métricas inventadas', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsTimesPage(isDemo: false, onTabSelected: (_) {}),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('times_empty')), findsOneWidget);
    expect(find.text('14h 20m'), findsNothing);
    expect(find.byKey(const ValueKey('times_chart')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('03.2 cambiar período no recicla cifras semanales', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsTimesPage(isDemo: true, onTabSelected: (_) {}),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('times_period_0')));
    await tester.pump();
    expect(find.byKey(const ValueKey('times_empty')), findsOneWidget);
    expect(find.byKey(const ValueKey('times_chart')), findsNothing);
  });
}
