import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/analytics/analytics.dart';
import 'package:eunora/features/wellbeing/wellbeing.dart';
import 'package:eunora/features/habits/habits.dart';
import 'package:eunora/features/home/home.dart';
import 'package:eunora/app/eunora_app.dart';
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

  EunoraApp demoApp() => EunoraApp(
    dependencies: AppDependencies(
      homeRepository: DemoHomeRepository(),
      analyticsRepository: DemoAnalyticsRepository(),
    ),
  );

  testWidgets('PR4: Inicio -> Tiempo y enfoque -> Progreso abre 03.6', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(demoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home_metric_focus_total')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsTimesPage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('times_tab_progreso')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsProgressPage), findsOneWidget);
    expect(find.text('Progreso y objetivos'), findsOneWidget);
    expect(find.byType(EunoraAnalyticsTimesPage), findsNothing);

    await tester.tap(find.byKey(const ValueKey('progress_back')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsTimesPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PR4: Inicio -> Bienestar -> Progreso abre 03.6', (tester) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(demoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home_metric_conscious_use')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsWellbeingPage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('wellbeing_tab_progreso')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsProgressPage), findsOneWidget);
    expect(find.text('Progreso y objetivos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'PR4: hábito con hora aparece en agenda y comparte completado',
    () async {
      final today = DateTime(2026, 10, 30);
      final habits = InMemoryHabitRepository();
      final home = DemoHomeRepository(date: today, habitRepository: habits);
      await habits.saveHabit(
        Habit(
          id: 'water',
          title: 'Tomar agua',
          category: 'Bienestar',
          frequency: HabitFrequency.daily,
          targetPerWeek: 7,
          scheduledTime: '10:45',
          agendaLinked: true,
        ),
      );

      final before = await home.loadToday();
      final activity = before.activities.singleWhere(
        (a) => a.id == 'habit:water',
      );
      expect(activity.title, 'Tomar agua');
      expect(activity.startsAt, DateTime(2026, 10, 30, 10, 45));
      expect(activity.hasFixedTime, isTrue);
      expect(activity.completed, isFalse);

      await home.setActivityCompleted(activityId: activity.id, completed: true);
      var after = await home.loadToday();
      expect(
        after.activities.singleWhere((a) => a.id == activity.id).completed,
        isTrue,
      );
      expect((await habits.loadHabits()).single.isCompletedOn(today), isTrue);
      expect(after.metrics.completedHabits, 1);

      await home.setActivityCompleted(
        activityId: activity.id,
        completed: false,
      );
      after = await home.loadToday();
      expect(
        after.activities.singleWhere((a) => a.id == activity.id).completed,
        isFalse,
      );
      expect((await habits.loadHabits()).single.isCompletedOn(today), isFalse);
    },
  );

  test(
    'PR4: sin horario no inventa hora, ni aparece fuera de su día',
    () async {
      final friday = DateTime(2026, 10, 30);
      final thursday = DateTime(2026, 10, 29);
      final habits = InMemoryHabitRepository([
        Habit(
          id: 'no-clock',
          title: 'Escribir diario',
          category: 'Personal',
          frequency: HabitFrequency.daily,
          targetPerWeek: 7,
          agendaLinked: true,
        ),
        Habit(
          id: 'tuesday',
          title: 'Salir a caminar',
          category: 'Bienestar',
          frequency: HabitFrequency.specificDays,
          targetPerWeek: 1,
          scheduledDays: const [DateTime.tuesday],
          agendaLinked: true,
        ),
        Habit(
          id: 'inactive',
          title: 'Pausado',
          category: 'Personal',
          frequency: HabitFrequency.daily,
          targetPerWeek: 7,
          agendaLinked: true,
          active: false,
        ),
      ]);
      for (final day in [friday, thursday]) {
        final view = await DemoHomeRepository(
          date: day,
          habitRepository: habits,
        ).loadToday();
        expect(
          view.activities.where((a) => a.id == 'habit:no-clock'),
          hasLength(1),
        );
        expect(
          view.activities
              .firstWhere((a) => a.id == 'habit:no-clock')
              .hasFixedTime,
          isFalse,
        );
        expect(view.activities.any((a) => a.id == 'habit:tuesday'), isFalse);
        expect(view.activities.any((a) => a.id == 'habit:inactive'), isFalse);
      }
    },
  );

  test(
    'PR4: hábitos flexibles aparecen como pendientes mientras falten metas',
    () async {
      final friday = DateTime(2026, 10, 30);
      final habits = InMemoryHabitRepository([
        Habit(
          id: 'flex',
          title: 'Leer libremente',
          category: 'Estudio',
          frequency: HabitFrequency.timesPerWeek,
          targetPerWeek: 2,
          agendaLinked: true,
        ),
      ]);
      final home = DemoHomeRepository(date: friday, habitRepository: habits);
      var view = await home.loadToday();
      expect(view.activities.any((a) => a.id == 'habit:flex'), isTrue);
      expect(
        view.metrics.totalHabits,
        1,
      ); // El resumen incluye flexibles; no les asigna horario.
      expect(
        view.activities.firstWhere((a) => a.id == 'habit:flex').hasFixedTime,
        isFalse,
      );

      await habits.setCompleted(
        habitId: 'flex',
        date: DateTime(2026, 10, 26),
        completed: true,
      );
      await habits.setCompleted(
        habitId: 'flex',
        date: DateTime(2026, 10, 28),
        completed: true,
      );
      view = await home.loadToday();
      expect(view.activities.any((a) => a.id == 'habit:flex'), isFalse);
    },
  );

  test('PR4: modo vacío también refleja los hábitos creados', () async {
    final day = DateTime(2026, 10, 30);
    final habits = InMemoryHabitRepository([
      Habit(
        id: 'empty-mode',
        title: 'Mi hábito real',
        category: 'Bienestar',
        frequency: HabitFrequency.daily,
        targetPerWeek: 7,
        agendaLinked: true,
      ),
    ]);
    final home = EmptyHomeRepository(date: day, habitRepository: habits);
    var view = await home.loadToday();
    expect(view.currentIntention, isNull);
    expect(view.activities.single.id, 'habit:empty-mode');
    await home.setActivityCompleted(
      activityId: 'habit:empty-mode',
      completed: true,
    );
    view = await home.loadToday();
    expect(view.activities.single.completed, isTrue);
  });

  testWidgets('PR4: hábito sin horario se puede marcar desde Inicio', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    final habits = InMemoryHabitRepository([
      Habit(
        id: 'widget-water',
        title: 'Hábito de prueba',
        category: 'Bienestar',
        frequency: HabitFrequency.daily,
        targetPerWeek: 7,
        agendaLinked: true,
      ),
    ]);
    final home = DemoHomeRepository(habitRepository: habits);
    await tester.pumpWidget(
      MaterialApp(home: EunoraHomePage(repository: home)),
    );
    await tester.pumpAndSettle();
    final label = find.text('Hábito de prueba');
    await tester.ensureVisible(label);
    await tester.pumpAndSettle();
    expect(find.text('Sin hora'), findsOneWidget);
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(
      (await habits.loadHabits()).single.isCompletedOn(DateTime.now()),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
