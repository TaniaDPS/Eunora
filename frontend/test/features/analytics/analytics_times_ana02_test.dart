import 'package:eunora/features/analytics/pages/analytics_times_page.dart';
import 'package:eunora/features/analytics/widgets/analytics_period_selector.dart';
import 'package:eunora/features/analytics/widgets/analytics_section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/analytics_p13_test.dart' show HistoryFake;

void main() {
  testWidgets('Tiempos usa el selector común y la ayuda en el encabezado', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = HistoryFake();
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
    expect(find.byType(AnalyticsPeriodSelector), findsOneWidget);
    final help = find.byKey(const ValueKey('times_capture_help'));
    expect(
      find.descendant(
        of: find.byType(EunoraAnalyticsSectionHeader),
        matching: help,
      ),
      findsOneWidget,
    );
    expect(
      tester.getCenter(help).dx,
      greaterThan(tester.getCenter(find.text('Tiempo y enfoque')).dx),
    );
    await tester.tap(help);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    Finder helpText(Finder matching) =>
        find.descendant(of: dialog, matching: matching);
    expect(
      helpText(find.text('¿Cómo se observan estos tiempos?')),
      findsOneWidget,
    );
    expect(helpText(find.text('Diagnóstico de captura')), findsNothing);
    expect(helpText(find.textContaining('Redes sociales')), findsOneWidget);
    expect(
      helpText(find.textContaining('sin contar las pausas ni los descansos')),
      findsOneWidget,
    );
    expect(
      helpText(find.textContaining('no significa cero minutos')),
      findsOneWidget,
    );
    await tester.tap(helpText(find.text('Entendido')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('real_period_today')));
    await tester.pumpAndSettle();
    expect(repository.periods.last, 'today');
    expect(find.text('Actualizar'), findsNothing);
    final scroll = find.byKey(const ValueKey('times_scroll'));
    await tester.dragFrom(
      tester.getTopLeft(scroll) + const Offset(140, 35),
      const Offset(0, 360),
    );
    await tester.pumpAndSettle();
    expect(repository.periods, ['week', 'today', 'today']);
    expect(find.byKey(const ValueKey('analytics_updated_at')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('real_period_month')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('analytics_no_usage')), findsNothing);
    expect(find.text('Sin datos'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
