import 'package:eunora/features/habits/habits.dart';
import 'package:eunora/features/home/home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Habit _dailyHabit(DateTime completedDay) => Habit(
  id: 'daily',
  title: 'Hábito diario',
  category: 'Bienestar',
  frequency: HabitFrequency.daily,
  targetPerWeek: 7,
  completedDates: {completedDay},
  agendaLinked: true,
);

void main() {
  final firstDay = DateTime(2026, 11, 1);
  final nextDay = DateTime(2026, 11, 2);

  test(
    'DemoHomeRepository usa el día actual en cada carga y escritura',
    () async {
      var now = DateTime(2026, 11, 1, 23, 59);
      final habits = InMemoryHabitRepository([_dailyHabit(firstDay)]);
      final home = DemoHomeRepository(
        habitRepository: habits,
        clock: () => now,
      );

      var dashboard = await home.loadToday();
      expect(dashboard.date, firstDay);
      expect(
        dashboard.activities
            .singleWhere((item) => item.id == 'habit:daily')
            .completed,
        isTrue,
      );

      now = DateTime(2026, 11, 2, 0, 1);
      dashboard = await home.loadToday();
      expect(dashboard.date, nextDay);
      expect(
        dashboard.activities
            .singleWhere((item) => item.id == 'habit:daily')
            .completed,
        isFalse,
      );

      await home.setActivityCompleted(
        activityId: 'habit:daily',
        completed: true,
      );
      final saved = (await habits.loadHabits()).single;
      expect(saved.isCompletedOn(firstDay), isTrue);
      expect(saved.isCompletedOn(nextDay), isTrue);

      final fixed = DemoHomeRepository(
        date: firstDay,
        clock: () => nextDay,
        habitRepository: habits,
      );
      expect((await fixed.loadToday()).date, firstDay);
    },
  );

  test(
    'EmptyHomeRepository usa el día actual y mantiene date como override fijo',
    () async {
      var now = DateTime(2026, 11, 1, 23, 59);
      final habits = InMemoryHabitRepository([_dailyHabit(firstDay)]);
      final home = EmptyHomeRepository(
        habitRepository: habits,
        clock: () => now,
      );

      expect((await home.loadToday()).date, firstDay);
      now = DateTime(2026, 11, 2, 0, 1);
      expect((await home.loadToday()).date, nextDay);
      await home.setActivityCompleted(
        activityId: 'habit:daily',
        completed: true,
      );
      expect((await habits.loadHabits()).single.isCompletedOn(nextDay), isTrue);

      final fixed = EmptyHomeRepository(
        date: firstDay,
        clock: () => nextDay,
        habitRepository: habits,
      );
      expect((await fixed.loadToday()).date, firstDay);
    },
  );

  testWidgets(
    'Inicio no usa el estado de ayer al marcar un hábito tras medianoche',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var now = DateTime(2026, 11, 1, 23, 59);
      final habits = InMemoryHabitRepository([_dailyHabit(firstDay)]);
      final home = DemoHomeRepository(
        habitRepository: habits,
        clock: () => now,
      );
      await tester.pumpWidget(
        MaterialApp(home: EunoraHomePage(repository: home)),
      );
      await tester.pumpAndSettle();

      now = DateTime(2026, 11, 2, 0, 1);
      final activity = find.byKey(const ValueKey('home_activity_habit:daily'));
      expect(activity, findsNothing);
      await home.setActivityCompleted(
        activityId: 'habit:daily',
        completed: true,
      );

      expect((await habits.loadHabits()).single.isCompletedOn(nextDay), isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
