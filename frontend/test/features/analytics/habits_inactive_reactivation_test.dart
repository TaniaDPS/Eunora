import 'package:eunora/features/habits/habits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Un hábito inactivo aparece en Todos mis hábitos y se puede reactivar',
    (tester) async {
      final repository = InMemoryHabitRepository([
        Habit(
          id: 'habit-paused',
          title: 'Leer por la noche',
          category: 'Estudio',
          frequency: HabitFrequency.daily,
          targetPerWeek: 7,
          active: false,
          agendaLinked: true,
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: EunoraMisHabitosPage(
            repository: repository,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Los hábitos pausados no cuentan como programados para hoy.
      expect(
        find.byKey(const ValueKey('habit_toggle_habit-paused')),
        findsNothing,
      );
      expect(
        find.text('No tienes hábitos programados para hoy.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Ver todos'));
      await tester.pumpAndSettle();

      final toggle = find.byKey(
        const ValueKey('habit_active_toggle_habit-paused'),
      );
      expect(toggle, findsOneWidget);
      expect(find.text('Estudio · Inactivo'), findsOneWidget);
      expect(tester.widget<Switch>(toggle).value, isFalse);

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect((await repository.loadHabits()).single.active, isTrue);
      expect(find.text('Estudio · Activo'), findsOneWidget);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      // La vista principal vuelve a mostrarlo entre los hábitos de hoy.
      expect(
        find.byKey(const ValueKey('habit_toggle_habit-paused')),
        findsOneWidget,
      );

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect((await repository.loadHabits()).single.active, isFalse);
      expect(find.text('Estudio · Inactivo'), findsOneWidget);
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(
        find.byKey(const ValueKey('habit_toggle_habit-paused')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
