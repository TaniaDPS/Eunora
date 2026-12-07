import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/goals/goals.dart';

void main() {
  for (final action in ['cancelar', 'quitar', 'cambiar']) {
    testWidgets('El selector de objetivos permite $action sin perder datos', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final goals = SharedGoalsRepository(
        taskCompletionStore: InMemoryFocusTaskCompletionStore(),
        seedDemo: true,
      );
      final messages = DemoMessagesInterventionsRepository();
      await messages.saveMessage(
        const EunoraMessage(
          id: 'message-linked',
          text: 'Recordar mi objetivo',
          triggers: {EunoraMessageTrigger.home},
          active: true,
          goalId: 'demo-proyecto',
          goalTitle: 'Trabajo proyecto',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsMessageEditorPage(
            repository: messages,
            homeRepository: DemoHomeRepository(goalsRepository: goals),
            goalsRepository: goals,
            onTabSelected: (_) {},
            message: (await messages.loadMessages()).firstWhere(
              (message) => message.id == 'message-linked',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final selector = find.text('Trabajo proyecto');
      await tester.ensureVisible(selector);
      await tester.tap(selector);
      await tester.pumpAndSettle();

      final modal = find.byKey(const ValueKey('eunora_selection_page'));
      if (action == 'cancelar') {
        // Simula el botón Atrás de Android en la ventana de selección.
        await tester.binding.handlePopRoute();
      } else if (action == 'quitar') {
        await tester.tap(
          find.descendant(of: modal, matching: find.text('Sin objetivo')),
        );
      } else {
        await tester.tap(
          find.descendant(
            of: modal,
            matching: find.text('Cuidar mi salud mental'),
          ),
        );
      }
      await tester.pumpAndSettle();

      final save = find.byKey(const ValueKey('message_save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final saved = (await messages.loadMessages()).firstWhere(
        (message) => message.id == 'message-linked',
      );
      if (action == 'cancelar') {
        expect(saved.goalId, 'demo-proyecto');
        expect(saved.goalTitle, 'Trabajo proyecto');
      } else if (action == 'quitar') {
        expect(saved.goalId, isNull);
        expect(saved.goalTitle, isNull);
      } else {
        expect(saved.goalId, 'demo-mental');
        expect(saved.goalTitle, 'Cuidar mi salud mental');
      }
      expect(tester.takeException(), isNull);
    });
  }
}
