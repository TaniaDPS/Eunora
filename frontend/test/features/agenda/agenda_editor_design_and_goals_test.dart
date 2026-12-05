import 'package:eunora/features/agenda/agenda.dart';
import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/shared/widgets/eunora_compact_selector.dart';
import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AgendaItem conserva objetivo y duración al actualizarse', () {
    const item = AgendaItem(
      id: 'prueba',
      title: 'Leer',
      subtitle: '45 min',
      kind: AgendaActivityKind.personal,
      goalId: 'goal-123',
      durationMinutes: 45,
    );
    final completed = item.copyWith(completed: true);
    expect(completed.goalId, 'goal-123');
    expect(completed.durationMinutes, 45);
    expect(completed.completed, isTrue);
  });

  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('05.3 invierte el fondo y mantiene los colores de categorías', (
    tester,
  ) async {
    setViewport(tester, const Size(360, 800));
    await tester.pumpWidget(const MaterialApp(home: EunoraAgendaEditorPage()));
    await tester.pumpAndSettle();

    final background = tester.widget<AgendaBackground>(
      find.byType(AgendaBackground),
    );
    expect(background.flipHorizontally, isFalse);

    final selector = find.byKey(const ValueKey('agenda_category_selector'));
    expect(find.byKey(const ValueKey('agenda_kind_work')), findsNothing);
    expect(
      tester.widget<EunoraCategorySelector>(selector).category,
      GoalCategory.wellbeing,
    );
    await tester.tap(selector);
    await tester.pumpAndSettle();
    final work = find.byKey(const ValueKey('agenda_kind_work'));
    final wellbeing = find.byKey(const ValueKey('agenda_kind_wellbeing'));
    expect(tester.widget<EunoraCategorySelector>(work).selected, isFalse);
    expect(tester.widget<EunoraCategorySelector>(wellbeing).selected, isTrue);
    expect(
      tester
          .widget<EunoraCompactSelector>(
            find.descendant(
              of: work,
              matching: find.byType(EunoraCompactSelector),
            ),
          )
          .background,
      EunoraTokens.teal100,
    );
    await tester.tap(work);
    await tester.pumpAndSettle();
    expect(
      tester.widget<EunoraCategorySelector>(selector).category,
      GoalCategory.work,
    );
    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(tester.widget<EunoraCategorySelector>(work).selected, isTrue);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<EunoraCategorySelector>(selector).category,
      GoalCategory.work,
    );
    final chooseTime = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const ValueKey('agenda_choose_time')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    final noTime = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const ValueKey('agenda_no_time')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect((chooseTime.decoration! as BoxDecoration).color, Colors.white);
    expect((noTime.decoration! as BoxDecoration).color, EunoraTokens.teal100);
    expect(
      ((noTime.decoration! as BoxDecoration).border! as Border).top.width,
      1,
    );
    final timeKey = find.byKey(const ValueKey('agenda_choose_time'));
    final noTimeKey = find.byKey(const ValueKey('agenda_no_time'));
    await tester.ensureVisible(timeKey);
    await tester.tap(timeKey);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    BoxDecoration decoration(Finder key) =>
        tester
                .widget<AnimatedContainer>(
                  find.descendant(
                    of: key,
                    matching: find.byType(AnimatedContainer),
                  ),
                )
                .decoration!
            as BoxDecoration;
    expect(decoration(timeKey).color, EunoraTokens.teal100);
    expect(decoration(noTimeKey).color, Colors.white);
    expect((decoration(timeKey).border! as Border).top.width, 1);
    await tester.tap(noTimeKey);
    await tester.pumpAndSettle();
    expect(decoration(timeKey).color, Colors.white);
    expect(decoration(noTimeKey).color, EunoraTokens.teal100);
    expect(find.byKey(const ValueKey('agenda_cancel')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('05.3 muestra y conserva objetivos nuevos en la actividad', (
    tester,
  ) async {
    setViewport(tester, const Size(360, 800));
    final repo = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
    );
    final store = AgendaSessionStore();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAgendaPage(store: store, goalsRepository: repo),
      ),
    );
    await tester.pumpAndSettle();

    await repo.saveGoal(
      const EunoraGoal(
        id: 'objetivo-nuevo',
        title: 'Cuidar mi bienestar',
        category: GoalCategory.wellbeing,
        duration: GoalDuration.continuous,
        steps: [],
      ),
    );
    await tester.tap(find.byKey(const ValueKey('agenda_add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agenda_activity_title')),
      'Leer un libro',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda_select_goal')),
    );
    expect(find.text('Objetivo relacionado'), findsOneWidget);
    expect(find.text('Sin objetivo relacionado'), findsOneWidget);
    final goalIcon = tester.widget<Image>(
      find.descendant(
        of: find.byKey(const ValueKey('agenda_select_goal')),
        matching: find.byType(Image),
      ),
    );
    expect(goalIcon.color, const Color(0xFF9B8548));
    expect(goalIcon.colorBlendMode, BlendMode.srcIn);
    await tester.tap(find.byKey(const ValueKey('agenda_select_goal')));
    await tester.pumpAndSettle();
    expect(find.text('Cuidar mi bienestar'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda_goal_objetivo-nuevo')));
    await tester.pumpAndSettle();
    final category = find.byKey(const ValueKey('agenda_category_selector'));
    await tester.ensureVisible(category);
    await tester.tap(category);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_kind_personal')));
    await tester.pumpAndSettle();
    final duration = find.byKey(const ValueKey('agenda_duration_selector'));
    await tester.ensureVisible(duration);
    await tester.tap(duration);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_duration_45')));
    await tester.pumpAndSettle();
    expect(tester.widget<EunoraCompactSelector>(duration).label, '45 min');
    await tester.tap(duration);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(tester.widget<EunoraCompactSelector>(duration).label, '45 min');
    await tester.tap(find.text('Guardar actividad'));
    await tester.pumpAndSettle();

    final added = store.items.last;
    expect(added.title, 'Leer un libro');
    expect(added.goalId, 'objetivo-nuevo');
    expect(added.kind, AgendaActivityKind.personal);
    expect(added.durationMinutes, 45);
    expect(added.time, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'editar planificación permite cambiar objetivo y tarea sin perder horario',
    (tester) async {
      setViewport(tester, const Size(360, 800));
      final repo = SharedGoalsRepository(
        taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      );
      await repo.saveGoal(
        const EunoraGoal(
          id: 'relink-a',
          title: 'Objetivo anterior',
          category: GoalCategory.study,
          duration: GoalDuration.continuous,
          steps: [GoalStep(id: 'relink-a1', title: 'Tarea anterior')],
        ),
      );
      await repo.saveGoal(
        const EunoraGoal(
          id: 'relink-b',
          title: 'Objetivo nuevo',
          category: GoalCategory.work,
          duration: GoalDuration.continuous,
          steps: [GoalStep(id: 'relink-b1', title: 'Tarea nueva')],
        ),
      );
      AgendaItem? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<AgendaItem>(
                  context,
                  MaterialPageRoute<AgendaItem>(
                    builder: (_) => EunoraAgendaEditorPage(
                      initial: AgendaItem(
                        id: 'planning',
                        title: 'Tarea anterior',
                        subtitle: 'Tarea',
                        kind: AgendaActivityKind.study,
                        source: AgendaSource.goalTask,
                        goalId: 'relink-a',
                        taskId: 'relink-a1',
                        scheduledDate: DateTime(2030, 1, 2),
                        time: const TimeOfDay(hour: 8, minute: 35),
                        durationMinutes: 30,
                      ),
                      serverPlanning: true,
                      goalsRepository: repo,
                      onSave: (item) async {
                        saved = item;
                      },
                    ),
                  ),
                ),
                child: const Text('Abrir editor'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir editor'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('agenda_select_goal')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('agenda_goal_relink-b')),
      );
      await tester.tap(find.byKey(const ValueKey('agenda_goal_relink-b')));
      await tester.pumpAndSettle();
      final taskField = find.byKey(const ValueKey('agenda_task_relink-b'));
      await tester.ensureVisible(taskField);
      await tester.tap(taskField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tarea nueva').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      expect(saved?.goalId, 'relink-b');
      expect(saved?.taskId, 'relink-b1');
      expect(saved?.title, 'Tarea nueva');
      expect(saved?.kind, AgendaActivityKind.work);
      expect(saved?.time, const TimeOfDay(hour: 8, minute: 35));
      expect(saved?.durationMinutes, 30);
      expect(saved?.scheduledDate, DateTime(2030, 1, 2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('AGE02 valida y guarda una duración personalizada', (
    tester,
  ) async {
    setViewport(tester, const Size(360, 800));
    AgendaItem? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAgendaEditorPage(
          onSave: (item) async {
            saved = item;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agenda_activity_title')),
      'Lectura',
    );
    final duration = find.byKey(const ValueKey('agenda_duration_selector'));
    await tester.ensureVisible(duration);
    await tester.tap(duration);
    await tester.pumpAndSettle();
    final other = find.byKey(const ValueKey('agenda_duration_60'));
    await tester.ensureVisible(other);
    await tester.tap(other);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('agenda_custom_duration'));
    await tester.ensureVisible(field);
    await tester.enterText(field, '0');
    await tester.tap(find.text('Guardar actividad'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(
      find.text('Ingresa una duración mayor a 0 minutos.'),
      findsOneWidget,
    );
    await tester.enterText(field, '1440');
    await tester.pumpAndSettle();
    expect(find.text('El límite de minutos es de 1439.'), findsOneWidget);
    await tester.tap(find.text('Guardar actividad'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    await tester.enterText(field, '75');
    await tester.pumpAndSettle();
    expect(find.text('Ingresa una duración en minutos'), findsOneWidget);
    await tester.tap(find.text('Guardar actividad'));
    await tester.pumpAndSettle();
    expect(saved?.durationMinutes, 75);
    expect(saved?.time, isNull);
  });

  testWidgets('05.3 permite cancelar y vuelve a Agenda sin guardar', (
    tester,
  ) async {
    setViewport(tester, const Size(360, 800));
    final store = AgendaSessionStore();
    final startingCount = store.items.length;
    await tester.pumpWidget(MaterialApp(home: EunoraAgendaPage(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agenda_activity_title')),
      'Actividad descartada',
    );
    await tester.tap(find.byKey(const ValueKey('agenda_cancel')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAgendaPage), findsOneWidget);
    expect(find.byType(EunoraAgendaEditorPage), findsNothing);
    expect(store.items.length, startingCount);
    expect(tester.takeException(), isNull);
  });

  testWidgets('05.3 crea la actividad en el día seleccionado', (tester) async {
    setViewport(tester, const Size(360, 800));
    final store = AgendaSessionStore();
    final yesterday = DateUtils.dateOnly(
      DateTime.now().subtract(const Duration(days: 1)),
    );

    await tester.pumpWidget(MaterialApp(home: EunoraAgendaPage(store: store)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('agenda_day_Ayer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_add')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('agenda_activity_title')),
      'Actividad de ayer nueva',
    );
    await tester.ensureVisible(find.text('Guardar actividad'));
    await tester.tap(find.text('Guardar actividad'));
    await tester.pumpAndSettle();

    final created = store.items.singleWhere(
      (item) => item.title == 'Actividad de ayer nueva',
    );
    expect(DateUtils.isSameDay(created.scheduledDate, yesterday), isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 640), Size(412, 915)]) {
    testWidgets('05.3 sin desbordes a ${size.width}x${size.height}', (
      tester,
    ) async {
      setViewport(tester, size);
      await tester.pumpWidget(
        const MaterialApp(home: EunoraAgendaEditorPage()),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('agenda_no_time')), findsOneWidget);
      expect(find.byKey(const ValueKey('agenda_cancel')), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('agenda_select_goal')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
