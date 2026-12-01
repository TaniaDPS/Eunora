import 'package:eunora/features/habits/habits.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/goals/goals.dart';

void main() {
  testWidgets('Agregar hábito no selecciona un objetivo opcional por defecto', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final habits = InMemoryHabitRepository();
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      seedDemo: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAgregarHabitoPage(
          habitRepository: habits,
          goalsRepository: goals,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sin objetivo relacionado'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('add_habit_title')),
      'Tomar agua',
    );
    // Cierra el teclado antes de desplazar y pulsar Guardar. De lo contrario,
    // el teclado puede cubrir el botón en el viewport de prueba.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final saveButton = find.byKey(const ValueKey('add_habit_save'));
    await tester.ensureVisible(saveButton);
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    final savedHabits = await habits.loadHabits();
    expect(savedHabits, hasLength(1));
    final saved = savedHabits.single;
    expect(saved.relatedGoalId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mis hábitos muestra el horario realmente configurado', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final habits = InMemoryHabitRepository([
      Habit(
        id: 'daily-no-time',
        title: 'Lectura diaria',
        category: 'Estudio',
        frequency: HabitFrequency.daily,
        targetPerWeek: 7,
      ),
      Habit(
        id: 'weekly-with-time',
        title: 'Caminar',
        category: 'Bienestar',
        frequency: HabitFrequency.timesPerWeek,
        targetPerWeek: 2,
        scheduledTime: '10:45',
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraMisHabitosPage(repository: habits, onTabSelected: (_) {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Diario'), findsOneWidget);
    expect(find.text('2 veces por semana · 10:45'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
