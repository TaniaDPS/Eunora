import 'package:eunora/features/wellbeing/wellbeing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final size in [
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets('Consejos se adapta a $size y mantiene el pie fijo', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsAdvicePage(
            advices: eunoraDemoAdvices,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Consejos de Eunora'), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_tab_2')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Los filtros muestran la categoría correspondiente', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsAdvicePage(
          advices: eunoraDemoAdvices,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('advice_card_pause')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('advice_filter_1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('advice_card_focus')), findsOneWidget);
    expect(find.byKey(const ValueKey('advice_card_pause')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sin historial se muestran consejos generales', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: EunoraAnalyticsAdvicePage(onTabSelected: (_) {})),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('advice_empty')), findsNothing);
    expect(find.byKey(const ValueKey('advice_card_focus')), findsOneWidget);
    expect(find.text('Consejos generales'), findsOneWidget);
    expect(find.text('Según tus registros'), findsNothing);
    expect(find.text('Para ti'), findsNothing);
    expect(
      find.text('No se basan en tus registros. Tú decides cuáles probar.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tocar un consejo abre una lectura completa', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: EunoraAnalyticsAdvicePage(onTabSelected: (_) {})),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('advice_card_sleep')));
    await tester.tap(find.byKey(const ValueKey('advice_card_sleep')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAdviceDetailPage), findsOneWidget);
    expect(find.text('¿Sabías que?'), findsOneWidget);
    expect(find.text('Cómo puedes probarlo'), findsOneWidget);
    expect(find.byKey(const ValueKey('advice_detail_scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
