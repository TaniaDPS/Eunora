import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/habits/habits.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  for (final editing in [false, true]) {
    testWidgets('Habit actions stay above navigation (editing: $editing)', (
      tester,
    ) async {
      viewport(tester, const Size(360, 640));
      final habit = Habit(
        id: 'habit-fixed',
        title: 'Leer',
        category: 'Bienestar',
        frequency: HabitFrequency.specificDays,
        targetPerWeek: 3,
        scheduledDays: const [1, 3, 5],
        scheduledTime: '08:30',
      );
      final repository = InMemoryHabitRepository([habit]);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAgregarHabitoPage(
            habitRepository: repository,
            habit: editing ? habit : null,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scroll = find.byKey(const ValueKey('habit_editor_scroll'));
      final footer = find.byKey(const ValueKey('habit_editor_footer'));
      final save = find.byKey(const ValueKey('add_habit_save'));
      final archive = find.byKey(const ValueKey('add_habit_archive'));
      final nav = find.byKey(const ValueKey('nav_tab_0'));
      expect(archive, findsNothing);
      expect(
        tester.getRect(footer).bottom,
        lessThanOrEqualTo(tester.getRect(nav).top),
      );
      expect(
        tester.getRect(scroll).bottom,
        lessThanOrEqualTo(tester.getRect(footer).top),
      );
      final before = tester.getRect(save);
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(of: scroll, matching: find.byType(Scrollable))
                .first,
          )
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(tester.getRect(save), before);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Message actions align, toggle, and open the tinted editor', (
    tester,
  ) async {
    viewport(tester, const Size(320, 700));
    final messages = EmptyMessagesInterventionsRepository();
    const text =
        'Puedo avanzar con calma y reconocer lo que he logrado, '
        'incluso cuando necesito tomarme un descanso para seguir.';
    await messages.saveMessage(
      const EunoraMessage(
        id: 'long',
        text: text,
        triggers: {EunoraMessageTrigger.home},
        active: true,
      ),
    );
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsMessagesPage(
          repository: messages,
          homeRepository: EmptyHomeRepository(),
          goalsRepository: goals,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final active = find.byKey(const ValueKey('message_active_long'));
    final edit = find.byKey(const ValueKey('message_edit_long'));
    final remove = find.byKey(const ValueKey('message_delete_long'));
    await tester.ensureVisible(active);
    await tester.pumpAndSettle();
    expect(tester.getCenter(active).dy, closeTo(tester.getCenter(edit).dy, 1));
    expect(tester.getCenter(edit).dy, closeTo(tester.getCenter(remove).dy, 1));
    expect(tester.widget<IconButton>(edit).color, EunoraTokens.ink);
    expect(tester.widget<Text>(find.text(text)).maxLines, isNull);
    await tester.tap(active);
    await tester.pumpAndSettle();
    expect((await messages.loadMessages()).single.active, isFalse);
    expect(find.text('Inactivo'), findsOneWidget);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final editor = find.byType(EunoraAnalyticsMessageEditorPage);
    expect(editor, findsOneWidget);
    void expectAssetColor(String asset, Color color) {
      final images = find.descendant(
        of: editor,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is AssetImage &&
              (widget.image as AssetImage).assetName == asset,
        ),
      );
      expect(images, findsWidgets);
      for (final image in tester.widgetList<Image>(images)) {
        expect(image.color, color);
        expect(image.colorBlendMode, BlendMode.srcIn);
      }
    }

    expectAssetColor('assets/icons/decorative/heart.png', EunoraTokens.pink600);
    final compasses = tester
        .widgetList<Image>(
          find.descendant(
            of: editor,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  widget.image is AssetImage &&
                  (widget.image as AssetImage).assetName ==
                      'assets/icons/features/compass.png',
            ),
          ),
        )
        .toList();
    expect(compasses, hasLength(2));
    expect(compasses.first.color, const Color(0xFF4A9A86));
    expect(compasses.first.colorBlendMode, BlendMode.srcIn);
    expect(compasses.last.color, isNull);
    expect(compasses.last.colorBlendMode, isNull);
    expectAssetColor('assets/icons/features/goal.png', const Color(0xFF9B8548));
    expect(tester.takeException(), isNull);
  });
}
