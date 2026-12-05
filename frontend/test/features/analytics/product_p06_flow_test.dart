import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/features/goals/pages/analytics_goal_editor_page.dart';
import 'package:eunora/features/goals/pages/analytics_goals_page.dart';
import 'package:eunora/features/habits/domain/habit.dart';
import 'package:eunora/features/habits/data/in_memory_habit_repository.dart';
import 'package:eunora/features/habits/pages/mis_habitos_page.dart';
import 'package:eunora/features/habits/pages/agregar_habito_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_product_p06_test.dart'
    show ProductHarness, ProductServer, goalDraft, habitDraft;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('an objective without tasks can be saved with zero progress', (
    tester,
  ) async {
    final h = ProductHarness(ProductServer());
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraGoalEditorPage(repository: h.goals, onTabSelected: (_) {}),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('goal_title_field')),
      'Un objetivo sin desglose',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    final save = find.byKey(const ValueKey('goal_save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final goal = (await h.goals.loadGoals()).single;
    expect(goal.steps, isEmpty);
    expect(goal.completion, 0);
    expect(goal.isCompleted, isFalse);
  });

  testWidgets(
    'editing only a habit title preserves configured seconds and local agenda choice',
    (tester) async {
      final habits = InMemoryHabitRepository([
        Habit(
          id: 'h',
          title: 'Caminar',
          category: 'Bienestar',
          frequency: HabitFrequency.daily,
          targetPerWeek: 7,
          scheduledTime: '08:30:15',
          agendaLinked: false,
        ),
      ]);
      final habit = (await habits.loadHabits()).single;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAgregarHabitoPage(
            habitRepository: habits,
            habit: habit,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('add_habit_title')),
        'Caminar con calma',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      final button = find.byKey(const ValueKey('add_habit_save'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      final saved = (await habits.loadHabits()).single;
      expect(saved.scheduledTime, '08:30:15');
      expect(saved.agendaLinked, isFalse);
      expect(saved.title, 'Caminar con calma');
    },
  );

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> open(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => page)),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    '100% progress does not select completion; explicit complete/reopen preserves tasks',
    (tester) async {
      viewport(tester);
      final server = ProductServer();
      final h = ProductHarness(server);
      await h.goals.saveGoal(goalDraft());
      var goal = (await h.goals.loadGoals()).single;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsGoalsPage(
            repository: h.goals,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final completionKey = 'goals_complete_${goal.id}';
      final completion = find.byKey(ValueKey(completionKey));
      expect(tester.widget<Switch>(completion).value, isFalse);
      expect(
        tester.widget<Switch>(completion).activeTrackColor,
        const Color(0xFF456EAB).withValues(alpha: .45),
      );
      expect(goal.isCompleted, isFalse);
      expect(goal.completedSteps, 1);

      server.rejectWrites = 503;
      await tapKey(tester, completionKey);
      expect(find.text('No se pudo actualizar el objetivo.'), findsOneWidget);
      expect((await h.goals.loadGoal(goal.id))!.isCompleted, isFalse);
      expect(tester.widget<Switch>(completion).onChanged, isNotNull);
      server.rejectWrites = null;

      await tapKey(tester, completionKey);
      goal = (await h.goals.loadGoal(goal.id))!;
      expect(goal.isCompleted, isTrue);
      expect(goal.completedSteps, 1);
      expect(tester.widget<Switch>(completion).value, isTrue);
      expect(find.text('Objetivo completado · 1 tarea'), findsOneWidget);
      expect(find.byType(EunoraGoalEditorPage), findsNothing);

      await tapKey(tester, 'goal_edit_${goal.id}');
      expect(find.byType(EunoraGoalEditorPage), findsOneWidget);
      expect(find.byKey(const ValueKey('goal_completed')), findsNothing);
      await tapKey(tester, 'goal_save');
      expect((await h.goals.loadGoal(goal.id))!.isCompleted, isTrue);

      await tapKey(tester, completionKey);
      final reopened = (await h.goals.loadGoal(goal.id))!;
      expect(reopened.isCompleted, isFalse);
      expect(reopened.completedSteps, 1);
      expect(tester.widget<Switch>(completion).value, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'goal archive is explicit and a failed request leaves list usable',
    (tester) async {
      viewport(tester);
      final server = ProductServer();
      final h = ProductHarness(server);
      await h.goals.saveGoal(goalDraft());
      final goal = (await h.goals.loadGoals()).single;
      await open(
        tester,
        EunoraAnalyticsGoalsPage(repository: h.goals, onTabSelected: (_) {}),
      );
      await tapKey(tester, 'goal_archive_${goal.id}');
      expect(find.textContaining('«${goal.title}»'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Archivar'))
            .style!
            .backgroundColor!
            .resolve({}),
        EunoraTokens.coral600,
      );
      expect(
        find.textContaining('Los hábitos y mensajes relacionados'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Ya no podrás volver a acceder a este objetivo'),
        findsOneWidget,
      );
      expect(server.goals[goal.id]!['archived_at'], isNull);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      server.rejectWrites = 503;
      await tapKey(tester, 'goal_archive_${goal.id}');
      await tester.tap(find.text('Archivar'));
      await tester.pumpAndSettle();
      expect(find.text('No se pudo archivar el objetivo.'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(find.byKey(ValueKey('goal_archive_${goal.id}')))
            .onPressed,
        isNotNull,
      );
      server.rejectWrites = null;
      await tapKey(tester, 'goal_archive_${goal.id}');
      await tester.tap(find.text('Archivar'));
      await tester.pumpAndSettle();
      expect(await h.goals.loadGoals(), isEmpty);
      expect(server.tasks, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'habit editing reuses the form, preserves history/zone/link and can remove the time',
    (tester) async {
      viewport(tester);
      final today = habitDay(DateTime.now());
      final old = today.subtract(const Duration(days: 150));
      final habits = InMemoryHabitRepository([
        Habit(
          id: 'h',
          title: 'Caminar',
          category: 'Bienestar',
          frequency: HabitFrequency.daily,
          targetPerWeek: 7,
          completedDates: {old},
          timeZone: 'Pacific/Auckland',
          scheduledTime: '08:30',
          relatedGoalId: 'archived-goal',
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraMisHabitosPage(repository: habits, onTabSelected: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'habit_edit_h');
      expect(find.byType(EunoraAgregarHabitoPage), findsOneWidget);
      expect(find.text('Editar hábito'), findsOneWidget);
      expect(find.text('Objetivo vinculado no disponible'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('add_habit_title')),
        'Caminar con calma',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tapKey(tester, 'add_habit_agenda_none');
      await tapKey(tester, 'add_habit_save');
      final saved = (await habits.loadHabits()).single;
      expect(saved.title, 'Caminar con calma');
      expect(saved.completedDates, {old});
      expect(saved.timeZone, 'Pacific/Auckland');
      expect(saved.relatedGoalId, 'archived-goal');
      expect(saved.scheduledTime, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'recorded habit history is available and archiving requires confirmation',
    (tester) async {
      viewport(tester);
      final day = habitDay(DateTime.now()).subtract(const Duration(days: 150));
      final habits = InMemoryHabitRepository([
        Habit(
          id: 'h',
          title: 'Caminar',
          category: 'Bienestar',
          frequency: HabitFrequency.daily,
          targetPerWeek: 7,
          completedDates: {day},
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraMisHabitosPage(repository: habits, onTabSelected: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      final mark = find.byKey(const ValueKey('habit_toggle_h'));
      expect(tester.widget<Switch>(mark).value, isFalse);
      expect(find.byIcon(Icons.more_horiz), findsNothing);
      await tester.tap(find.text('Ver todos'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'habit_history_h');
      expect(find.text('Cumplimientos registrados'), findsOneWidget);
      expect(
        find.text(
          'Últimos 366 días. La meta semanal usa la configuración actual.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}/${day.year}',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'habit_archive_h');
      expect(find.textContaining('«Caminar»'), findsOneWidget);
      expect(find.textContaining('registros de cumplimiento'), findsOneWidget);
      expect(
        find.textContaining('Ya no podrás volver a acceder a este hábito'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Archivar'))
            .style!
            .backgroundColor!
            .resolve({}),
        EunoraTokens.coral600,
      );
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(await habits.loadHabits(), hasLength(1));
      expect(find.byType(EunoraMisHabitosPage), findsOneWidget);
      await tapKey(tester, 'habit_archive_h');
      await tester.tap(find.widgetWithText(FilledButton, 'Archivar'));
      await tester.pumpAndSettle();
      expect(await habits.loadHabits(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed completion is visible and does not mark the habit as completed',
    (tester) async {
      viewport(tester);
      final server = ProductServer();
      final h = ProductHarness(server);
      await h.habits.saveHabit(habitDraft());
      final id = server.habits.keys.single;
      server.rejectWrites = 503;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraMisHabitosPage(
            repository: h.habits,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'habit_toggle_$id');
      expect(
        find.text('No pudimos guardar el cumplimiento. Reintenta.'),
        findsOneWidget,
      );
      expect(server.completions, isEmpty);
      server.rejectWrites = null;
      await tapKey(tester, 'habit_toggle_$id');
      expect(server.completions, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
}
