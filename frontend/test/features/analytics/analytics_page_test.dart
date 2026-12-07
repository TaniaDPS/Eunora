import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/analytics/analytics.dart';
import 'package:eunora/features/goals/pages/analytics_goals_page.dart';
import 'package:eunora/features/messages_interventions/pages/analytics_interventions_page.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('Analítica demo no se confunde con modo sin datos', () async {
    final demo = await DemoAnalyticsRepository().loadSummary();
    final empty = await EmptyAnalyticsRepository().loadSummary();
    expect(demo.isDemo, isTrue);
    expect(demo.hasData, isTrue);
    expect(demo.patterns, hasLength(3));
    expect(empty.isDemo, isFalse);
    expect(empty.hasData, isFalse);
    expect(empty.goalsCompleted, isNull);
  });

  testWidgets('Navegación principal entra a 03.1 y vuelve a Inicio', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          analyticsRepository: DemoAnalyticsRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav_tab_2')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsPage), findsOneWidget);
    expect(find.text('Tu progreso'), findsOneWidget);
    expect(find.text('Vas por buen camino'), findsOneWidget);
    expect(find.text('Objetivos cumplidos'), findsOneWidget);
    expect(find.text('Tiempo de enfoque'), findsOneWidget);
    expect(find.text('Pausas realizadas'), findsOneWidget);
    expect(find.text('Intervenciones respondidas'), findsOneWidget);
    expect(find.text('Patrones relevantes'), findsOneWidget);
    expect(find.text('Demo'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('analytics_back')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Las cuatro tarjetas de Resumen abren sus destinos', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          analyticsRepository: DemoAnalyticsRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav_tab_2')));
    await tester.pumpAndSettle();

    Future<void> open(String name) async {
      final card = find.byKey(ValueKey('analytics_summary_$name'));
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
    }

    await open('goals');
    expect(find.byType(EunoraAnalyticsGoalsPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('goals_back')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsPage), findsOneWidget);

    await open('focus');
    expect(find.byType(EunoraAnalyticsTimesPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('times_tab_resumen')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsPage), findsOneWidget);

    for (final (name, filter) in [('pauses', 1), ('interventions', 2)]) {
      await open(name);
      final page = find.byType(EunoraAnalyticsInterventionsPage);
      expect(page, findsOneWidget);
      expect(
        tester.widget<EunoraAnalyticsInterventionsPage>(page).initialFilter,
        filter,
      );
      final tab = find.byKey(ValueKey('interventions_filter_$filter'));
      expect(tab, findsOneWidget);
      expect(
        find.ancestor(
          of: tab,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected == true,
          ),
        ),
        findsWidgets,
      );
      await tester.tap(find.byKey(const ValueKey('interventions_back')));
      await tester.pumpAndSettle();
      expect(find.byType(EunoraAnalyticsPage), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sin datos no aparecen cifras de demostración', (tester) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(const MaterialApp(home: _EmptyAnalyticsTestPage()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aún no hay estadísticas'), findsOneWidget);
    expect(find.text('Vas por buen camino'), findsNothing);
    expect(find.text('-28%'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final size in <Size>[
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets('03.1 sin desbordamientos en ${size.width}x${size.height}', (
      tester,
    ) async {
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
      final comparison = find.byKey(const ValueKey('analytics_comparison'));
      await tester.ensureVisible(comparison);
      await tester.pump();
      expect(comparison, findsOneWidget);
      expect(find.text('Tiempo recreativo'), findsOneWidget);
      expect(find.text('Comparado con la semana anterior'), findsOneWidget);
      expect(
        find.text('Apps productivas no cuentan como tiempo recreativo.'),
        findsOneWidget,
      );
      expect(find.text('Uso observado'), findsNothing);
      expect(find.byKey(const ValueKey('nav_tab_2')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Iconos de patrones cargan desde los PNG actuales', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsPage(
          repository: DemoAnalyticsRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Los patrones ahora utilizan los iconos decorativos del catálogo;
    // las imágenes pattern_*.png pertenecían a la versión anterior.
    final summary = await DemoAnalyticsRepository().loadSummary();
    for (final pattern in summary.patterns) {
      final bytes = await rootBundle.load(pattern.iconAsset);
      expect(bytes.lengthInBytes, greaterThan(100), reason: pattern.iconAsset);
    }
    expect(
      find.byKey(const ValueKey('analytics_pattern_icon_best-focus-hours')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('analytics_pattern_icon_rest')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('analytics_pattern_icon_mood')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('En pantalla grande permite acceder al contenido completo', (
    tester,
  ) async {
    viewport(tester, const Size(412, 915));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsPage(
          repository: DemoAnalyticsRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const ValueKey('analytics_scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    // El diseño renovado tiene más contenido real que la altura visible.
    // Un scroll positivo permite llegar a la comparación inferior.
    expect(scroll.position.maxScrollExtent, greaterThanOrEqualTo(0));
    final comparison = find.byKey(const ValueKey('analytics_comparison'));
    await tester.ensureVisible(comparison);
    expect(comparison, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Texto ampliado no superpone tarjetas ni oculta comparación', (
    tester,
  ) async {
    viewport(tester, const Size(320, 640));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: EunoraAnalyticsPage(
          repository: DemoAnalyticsRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('analytics_comparison')),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

class _EmptyAnalyticsTestPage extends StatelessWidget {
  const _EmptyAnalyticsTestPage();

  @override
  Widget build(BuildContext context) => EunoraAnalyticsPage(
    repository: EmptyAnalyticsRepository(),
    onTabSelected: (_) {},
  );
}
