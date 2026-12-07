import 'package:eunora/features/analytics/analytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/goals/goals.dart';

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('03.6 los datos demo son separados del modo vacío', () async {
    final demo = await DemoProgressRepository().loadOverview();
    final empty = await EmptyProgressRepository().loadOverview();
    expect(demo.hasData, isTrue);
    expect(demo.goals, hasLength(2));
    expect(demo.goals[0].completion, closeTo(2 / 3, 0.001));
    expect(demo.breaksAndInterventions, 4);
    expect(empty.hasData, isFalse);
    expect(empty.goalsCompletedThisWeek, isNull);
  });

  for (final size in [
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets('03.6 mantiene encabezado, scroll y barra en $size', (
      tester,
    ) async {
      viewport(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsProgressPage(
            repository: DemoProgressRepository(),
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Progreso y objetivos'), findsOneWidget);
      expect(find.byKey(const ValueKey('progress_goals_kpi')), findsOneWidget);
      expect(find.byKey(const ValueKey('progress_breaks_kpi')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('progress_goals_kpi'))),
        tester.getSize(find.byKey(const ValueKey('progress_breaks_kpi'))),
      );
      expect(
        find.byKey(const ValueKey('progress_goal_mental-health')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('progress_goal_project-work')),
        findsOneWidget,
      );
      final tab = find.byKey(const ValueKey('progress_tab_progreso'));
      final headerY = tester.getTopLeft(tab).dy;
      await tester.drag(
        find.byKey(const ValueKey('progress_scroll')),
        const Offset(0, -250),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(tab).dy, headerY);
      expect(find.byKey(const ValueKey('nav_tab_2')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mis hábitos usa el encabezado común y un único Ver todos', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsProgressPage(
          repository: DemoProgressRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final heading = find.text('Mis hábitos');
    final card = find.byKey(const ValueKey('progress_habits'));
    final link = find.byKey(const ValueKey('progress_all_habits'));
    expect(heading, findsOneWidget);
    expect(link, findsOneWidget);
    expect(find.descendant(of: card, matching: heading), findsNothing);
    expect(
      find.descendant(of: card, matching: find.text('Ver todos')),
      findsNothing,
    );
    expect(
      tester.widget<Text>(heading).style,
      tester.widget<Text>(find.text('Mis objetivos')).style,
    );
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(link).dx,
      greaterThan(tester.getCenter(heading).dx),
    );
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.textContaining('Hábitos completados hoy:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('03.6 sin registros no inventa cifras del ejemplo', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsProgressPage(
          repository: EmptyProgressRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('progress_empty')), findsOneWidget);
    expect(find.text('3/5'), findsNothing);
    final tips = find.byKey(const ValueKey('progress_more_tips'));
    await tester.ensureVisible(tips);
    await tester.tap(tips);
    await tester.pumpAndSettle();
    expect(find.text('Consejos generales'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('advice_back')));
    await tester.pumpAndSettle();
    expect(find.text('Cuidar mi salud mental'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('03.6 permite consultar los objetivos sin modificarlos', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsProgressPage(
          repository: DemoProgressRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('progress_all_goals')));
    await tester.pumpAndSettle();
    expect(find.text('Mis objetivos'), findsWidgets);
    expect(
      find.byKey(const ValueKey('progress_sheet_goal_mental-health')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('El botón Progreso de Resumen abre 03.6 y puede regresar', (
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
    final before = tester
        .getTopLeft(find.byKey(const ValueKey('analytics_tab_resumen')))
        .dy;
    await tester.tap(find.byKey(const ValueKey('analytics_tab_progreso')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsProgressPage), findsOneWidget);
    expect(find.text('3/5'), findsOneWidget);
    final after = tester
        .getTopLeft(find.byKey(const ValueKey('progress_tab_progreso')))
        .dy;
    expect(after, closeTo(before, 0.1));
    await tester.tap(find.byKey(const ValueKey('progress_back')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsPage), findsOneWidget);
    expect(find.byType(EunoraAnalyticsProgressPage), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
