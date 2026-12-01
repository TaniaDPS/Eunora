import 'package:eunora/features/wellbeing/wellbeing.dart';
import 'package:eunora/features/habits/habits.dart';
import 'package:eunora/features/home/home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('PR4: Inicio recarga hábitos al regresar de ambos accesos', (
    tester,
  ) async {
    setViewport(tester);
    final habits = InMemoryHabitRepository([
      Habit(
        id: 'sync',
        title: 'Hábito sincronizado',
        category: 'Bienestar',
        frequency: HabitFrequency.daily,
        targetPerWeek: 7,
        agendaLinked: true,
      ),
    ]);
    final home = DemoHomeRepository(habitRepository: habits);
    final today = DateTime.now();

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraHomePage(
          repository: home,
          onOpenFocusTimes: () async {
            await habits.setCompleted(
              habitId: 'sync',
              date: today,
              completed: true,
            );
          },
          onOpenConsciousUse: () async {
            await habits.setCompleted(
              habitId: 'sync',
              date: today,
              completed: false,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0/1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home_metric_focus_total')));
    await tester.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    expect(
      (await home.loadToday()).activities
          .singleWhere((activity) => activity.id == 'habit:sync')
          .completed,
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('home_metric_conscious_use')));
    await tester.pumpAndSettle();
    expect(find.text('0/1'), findsOneWidget);
    expect(
      (await home.loadToday()).activities
          .singleWhere((activity) => activity.id == 'habit:sync')
          .completed,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('PR4: tarjeta y detalle de foco usan el historial completo', (
    tester,
  ) async {
    setViewport(tester);
    final records = await DemoWellbeingRepository().loadRecords();
    final pattern = WellbeingAnalysis(records)
        .patterns(records)
        .firstWhere((item) => item.id == 'best-focus-hours');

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
      find.text(
        'Los patrones consideran todo tu historial, no solo el período del gráfico.',
      ),
      findsOneWidget,
    );
    expect(find.text(pattern.description), findsOneWidget);

    final card = find.byKey(
      const ValueKey('wellbeing_pattern_best-focus-hours'),
    );
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsFocusPatternPage), findsOneWidget);
    // La descripción de la tarjeta y la conclusión del detalle deben indicar
    // la misma hora, incluso después de elegir el período Hoy en el gráfico.
    final hour = RegExp(r'(\d{2}):00')
        .firstMatch(pattern.description)!
        .group(1)!;
    expect(find.textContaining('alrededor de las $hour:00'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
