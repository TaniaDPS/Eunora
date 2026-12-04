import 'package:eunora/features/agenda/agenda.dart';
import 'package:eunora/core/theme/eunora_tokens.dart';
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

    final work = tester.widget<AgendaChoiceChip>(
      find.byKey(const ValueKey('agenda_kind_work')),
    );
    expect(work.alwaysColored, isTrue);
    expect(work.selected, isFalse);
    final wellbeing = tester.widget<AgendaChoiceChip>(
      find.byKey(const ValueKey('agenda_kind_wellbeing')),
    );
    expect(wellbeing.selected, isTrue);

    await tester.tap(find.byKey(const ValueKey('agenda_kind_work')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AgendaChoiceChip>(
            find.byKey(const ValueKey('agenda_kind_work')),
          )
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<AgendaChoiceChip>(
            find.byKey(const ValueKey('agenda_kind_wellbeing')),
          )
          .selected,
      isFalse,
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
    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda_kind_personal')),
    );
    await tester.tap(find.byKey(const ValueKey('agenda_kind_personal')));
    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda_duration_45')),
    );
    await tester.tap(find.byKey(const ValueKey('agenda_duration_45')));
    await tester.pumpAndSettle();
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
