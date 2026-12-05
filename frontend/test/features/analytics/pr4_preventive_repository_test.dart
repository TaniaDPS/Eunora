import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/goals/goals.dart';

void main() {
  test(
    'El modo vacío permite crear mensajes y Progreso lee el mismo repositorio',
    () async {
      final messages = EmptyMessagesInterventionsRepository();
      final goals = SharedGoalsRepository(
        taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      );
      final dependencies = AppDependencies(
        homeRepository: EmptyHomeRepository(),
        goalsRepository: goals,
        messagesInterventionsRepository: messages,
      );
      expect(await messages.loadMessages(), isEmpty);

      const message = EunoraMessage(
        id: 'first-message',
        text: 'Avanzar con calma.',
        triggers: {EunoraMessageTrigger.home},
        active: true,
      );

      await messages.saveMessage(message);
      expect((await messages.loadMessages()).single.text, message.text);

      var overview = await dependencies.progressRepository.loadOverview();
      expect(overview.messages, [message.text]);

      const updatedMessage = EunoraMessage(
        id: 'first-message',
        text: 'Avanzar con calma, paso a paso.',
        triggers: {EunoraMessageTrigger.home},
        active: true,
      );
      await messages.saveMessage(updatedMessage);
      overview = await dependencies.progressRepository.loadOverview();
      expect(overview.messages, [updatedMessage.text]);

      await messages.setMessageActive(messageId: message.id, active: false);
      expect((await messages.loadMessages()).single.active, isFalse);
      overview = await dependencies.progressRepository.loadOverview();
      expect(overview.messages, [updatedMessage.text]);

      await messages.deleteMessage(message.id);
      expect(await messages.loadMessages(), isEmpty);
      overview = await dependencies.progressRepository.loadOverview();
      expect(overview.messages, isEmpty);
    },
  );

  testWidgets('03.6 ofrece crear el primer objetivo desde el estado vacío', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsProgressPage(
          repository: EmptyProgressRepository(),
          goalsRepository: goals,
          homeRepository: EmptyHomeRepository(),
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Crear mi primer objetivo'), findsOneWidget);
    await tester.tap(find.text('Crear mi primer objetivo'));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraAnalyticsGoalsPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
