import 'package:eunora/features/analytics/analytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  for (final size in <Size>[
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets(
      'Las pestañas mantienen altura y coordenadas entre 03.1 y 03.2 en $size',
      (tester) async {
        viewport(tester, size);

        await tester.pumpWidget(
          MaterialApp(
            home: EunoraAnalyticsPage(
              repository: DemoAnalyticsRepository(),
              onTabSelected: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Demo'), findsNothing);
        final summaryRect = tester.getRect(
          find.byKey(const ValueKey('analytics_tab_resumen')),
        );

        await tester.tap(find.byKey(const ValueKey('analytics_tab_tiempos')));
        await tester.pumpAndSettle();
        final timesRect = tester.getRect(
          find.byKey(const ValueKey('times_tab_tiempos')),
        );

        expect(timesRect.top, closeTo(summaryRect.top, 0.1));
        expect(timesRect.height, closeTo(summaryRect.height, 0.1));
        expect(
          timesRect.left,
          closeTo(summaryRect.left + summaryRect.width + 6, 1.0),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Las pestañas quedan visibles al desplazar las listas', (
    tester,
  ) async {
    viewport(tester, const Size(320, 640));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsPage(
          repository: DemoAnalyticsRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tab = find.byKey(const ValueKey('analytics_tab_resumen'));
    final before = tester.getTopLeft(tab).dy;
    await tester.drag(
      find.byKey(const ValueKey('analytics_scroll')),
      const Offset(0, -420),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(tab).dy, before);
    expect(tester.takeException(), isNull);
  });
}
