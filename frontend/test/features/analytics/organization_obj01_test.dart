import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/shared/widgets/eunora_compact_selector.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/habits/data/in_memory_habit_repository.dart';
import 'package:eunora/features/habits/domain/habit.dart';
import 'package:eunora/features/habits/pages/agregar_habito_page.dart';
import 'package:eunora/shared/widgets/organization_concepts_help.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void viewport(WidgetTester tester, {Size size = const Size(360, 800)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  SharedGoalsRepository goalsRepository() => SharedGoalsRepository(
    taskCompletionStore: InMemoryFocusTaskCompletionStore(),
  );

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('OBJ01: shared guidance is optional, persistent and reusable', (
    tester,
  ) async {
    viewport(tester, size: const Size(320, 640));
    final goals = goalsRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraGoalEditorPage(repository: goals, onTabSelected: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.help_rounded), findsOneWidget);
    expect(find.text('¿Objetivo, tarea o hábito?'), findsNothing);
    expect(
      find.byKey(const ValueKey('organization_concepts_dialog')),
      findsNothing,
    );
    await tester.enterText(
      find.byKey(const ValueKey('goal_title_field')),
      'Terminar un informe',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tapKey(tester, 'organization_concepts_help');
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('¿Qué estás creando?'), findsOneWidget);
    for (final title in ['Intención', 'Objetivo', 'Tarea', 'Hábito']) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(
      find.byKey(const ValueKey('organization_concepts_understood')),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.help_outline_rounded), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('goal_title_field')))
          .controller!
          .text,
      'Terminar un informe',
    );
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool(OrganizationConceptsHelp.seenKey), isTrue);

    final habits = InMemoryHabitRepository();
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
    expect(find.byIcon(Icons.help_outline_rounded), findsOneWidget);
    final habitHelp = find.byKey(const ValueKey('organization_concepts_help'));
    final habitTitle = find.text('Crear hábito');
    expect(
      tester.getCenter(habitHelp).dx,
      greaterThan(tester.getCenter(habitTitle).dx),
    );
    expect(
      tester.getCenter(habitHelp).dy,
      closeTo(tester.getCenter(habitTitle).dy, 2),
    );
    expect(find.text('¿Objetivo, tarea o hábito?'), findsNothing);
    await tapKey(tester, 'organization_concepts_help');
    expect(
      find.byKey(const ValueKey('organization_concepts_dialog')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('organization_concepts_understood')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'OBJ01: editing has the help beside the title and closes safely',
    (tester) async {
      viewport(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraGoalEditorPage(
            repository: goalsRepository(),
            onTabSelected: (_) {},
            goal: const EunoraGoal(
              id: 'existing-goal',
              title: 'Leer un libro',
              category: GoalCategory.personal,
              duration: GoalDuration.noDate,
              steps: [],
              supportMessage: 'Sigue a tu ritmo',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final help = find.byKey(const ValueKey('organization_concepts_help'));
      final title = find.text('Editar objetivo');
      expect(
        tester.getCenter(help).dx,
        greaterThan(tester.getCenter(title).dx),
      );
      expect(tester.getCenter(help).dy, closeTo(tester.getCenter(title).dy, 2));
      await tapKey(tester, 'organization_concepts_help');
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(tester.getRect(find.byType(BottomSheet)).bottom, closeTo(800, 2));
      await tapKey(tester, 'organization_concepts_close');
      expect(find.byType(BottomSheet), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('goal_message_field')),
          matching: find.text('Sigue a tu ritmo'),
        ),
        findsOneWidget,
      );
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getBool(OrganizationConceptsHelp.seenKey), isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('OBJ01: goal deadlines explain their meaning and save tasks', (
    tester,
  ) async {
    viewport(tester);
    final goals = goalsRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraGoalEditorPage(repository: goals, onTabSelected: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Plazo del objetivo'), findsOneWidget);
    expect(find.textContaining('¿Cuándo quieres alcanzarlo?'), findsNothing);
    expect(
      find.text('Divide tu objetivo en acciones concretas.'),
      findsOneWidget,
    );
    expect(find.text('Mensaje de apoyo · Opcional'), findsOneWidget);
    final categorySelector = find.byKey(
      const ValueKey('goal_category_selector'),
    );
    final durationSelector = find.byKey(
      const ValueKey('goal_duration_selector'),
    );
    expect(categorySelector, findsOneWidget);
    expect(durationSelector, findsOneWidget);
    expect(find.byKey(const ValueKey('goal_category_wellbeing')), findsNothing);
    expect(find.byKey(const ValueKey('goal_duration_noDate')), findsNothing);
    await tapKey(tester, 'goal_category_selector');
    expect(find.byKey(const ValueKey('eunora_selection_page')), findsOneWidget);
    for (final category in GoalCategory.values) {
      expect(
        find.byKey(ValueKey('goal_category_${category.name}')),
        findsOneWidget,
      );
    }
    expect(
      EunoraCategorySelector.background(GoalCategory.work),
      EunoraTokens.teal100,
    );
    await tapKey(tester, 'goal_category_work');
    expect(find.byKey(const ValueKey('eunora_selection_page')), findsNothing);
    expect(
      find.descendant(of: categorySelector, matching: find.text('Trabajo')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('goal_completed')), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('goal_title_field')),
      'Cuidar mi bienestar',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tapKey(tester, 'goal_duration_selector');
    for (final duration in GoalDuration.values) {
      expect(
        find.byKey(ValueKey('goal_duration_${duration.name}')),
        findsOneWidget,
      );
    }
    await tapKey(tester, 'goal_duration_noDate');
    expect(find.textContaining('sin una fecha límite'), findsOneWidget);
    await tapKey(tester, 'goal_duration_selector');
    await tapKey(tester, 'goal_duration_continuous');
    expect(find.textContaining('No tiene fecha final'), findsOneWidget);
    await tapKey(tester, 'goal_add_step');
    await tester.enterText(find.byType(TextField).at(1), 'Salir a caminar');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tapKey(tester, 'goal_save');
    final saved = (await goals.loadGoals()).single;
    expect(saved.category, GoalCategory.work);
    expect(saved.duration, GoalDuration.continuous);
    expect(saved.deadline, isNull);
    expect(saved.steps.single.title, 'Salir a caminar');
    expect(saved.completed, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Compact goal selectors preserve existing values on dismissal', (
    tester,
  ) async {
    viewport(tester, size: const Size(320, 640));
    final goals = goalsRepository();
    final date = DateTime.now().add(const Duration(days: 7));
    final goal = EunoraGoal(
      id: 'compact-edit',
      title: 'Leer un libro',
      category: GoalCategory.personal,
      duration: GoalDuration.date,
      deadline: date,
      steps: const [],
      supportMessage: 'Sigue a tu ritmo',
    );
    await goals.saveGoal(goal);
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraGoalEditorPage(
          repository: goals,
          goal: goal,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final category = find.byKey(const ValueKey('goal_category_selector'));
    final duration = find.byKey(const ValueKey('goal_duration_selector'));
    final dateLabel = '${date.day}/${date.month}/${date.year}';
    expect(
      find.descendant(of: category, matching: find.text('Personal')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: duration, matching: find.text(dateLabel)),
      findsOneWidget,
    );
    await tapKey(tester, 'goal_category_selector');
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: category, matching: find.text('Personal')),
      findsOneWidget,
    );
    await tapKey(tester, 'goal_duration_selector');
    await tapKey(tester, 'goal_duration_date');
    expect(find.byType(DatePickerDialog), findsOneWidget);
    final cancelLabel = MaterialLocalizations.of(
      tester.element(find.byType(DatePickerDialog)),
    ).cancelButtonLabel;
    await tester.tap(find.text(cancelLabel));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: duration, matching: find.text(dateLabel)),
      findsOneWidget,
    );
    await tapKey(tester, 'goal_save');
    final saved = (await goals.loadGoals()).single;
    expect(saved.category, GoalCategory.personal);
    expect(saved.duration, GoalDuration.date);
    expect(saved.deadline, date);
    expect(saved.supportMessage, 'Sigue a tu ritmo');
    expect(tester.takeException(), isNull);
  });

  testWidgets('OBJ01: a habit can be saved without a goal or fixed time', (
    tester,
  ) async {
    viewport(tester);
    final habits = InMemoryHabitRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAgregarHabitoPage(
          habitRepository: habits,
          goalsRepository: goalsRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('¿Qué quieres repetir?'), findsOneWidget);
    expect(find.textContaining('hábito independiente'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('add_habit_title')),
      'Leer todos los días',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tapKey(tester, 'add_habit_frequency_daily');
    final noTime = find.byKey(const ValueKey('add_habit_agenda_none'));
    final withTime = find.byKey(const ValueKey('add_habit_agenda_time'));
    await tester.ensureVisible(noTime);
    expect(
      tester.getCenter(noTime).dx,
      greaterThan(tester.getCenter(withTime).dx),
    );
    expect(tester.getSize(noTime).height, 50);
    expect(tester.getSize(withTime).height, 50);
    expect(find.byKey(const ValueKey('add_habit_archive')), findsNothing);
    await tapKey(tester, 'add_habit_agenda_none');
    await tapKey(tester, 'add_habit_save');
    final saved = (await habits.loadHabits()).single;
    expect(saved.frequency, HabitFrequency.daily);
    expect(saved.targetPerWeek, 7);
    expect(saved.relatedGoalId, isNull);
    expect(saved.scheduledTime, isNull);
    expect(tester.takeException(), isNull);
  });
}
