import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/goals/goals.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Messages extends EmptyMessagesInterventionsRepository {
  bool reject = false;
  int deletes = 0;

  @override
  Future<void> deleteMessage(String messageId) async {
    deletes++;
    if (reject) throw StateError('No disponible');
    await super.deleteMessage(messageId);
  }
}

void main() {
  testWidgets(
    'OBJ02: cancelar, error y eliminación actualizan solo el mensaje elegido',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = _Messages();
      await repository.saveMessage(
        const EunoraMessage(
          id: 'keep',
          text: 'Sigo avanzando',
          triggers: {EunoraMessageTrigger.home},
          active: false,
        ),
      );
      await repository.saveMessage(
        const EunoraMessage(
          id: 'remove',
          text: 'Un paso a la vez',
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
            repository: repository,
            homeRepository: EmptyHomeRepository(),
            goalsRepository: goals,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final remove = find.byKey(const ValueKey('message_delete_remove'));
      Future<void> openDelete() async {
        await tester.ensureVisible(remove);
        await tester.tap(remove);
        await tester.pumpAndSettle();
        expect(find.text('¿Eliminar mensaje?'), findsOneWidget);
        expect(find.text('«Un paso a la vez»'), findsOneWidget);
      }

      await openDelete();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(repository.deletes, 0);
      expect(await repository.loadMessages(), hasLength(2));

      repository.reject = true;
      await openDelete();
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
      await tester.pumpAndSettle();
      expect(repository.deletes, 1);
      expect(await repository.loadMessages(), hasLength(2));
      expect(
        find.textContaining('No pudimos confirmar la eliminación'),
        findsOneWidget,
      );
      expect(remove, findsOneWidget);

      repository.reject = false;
      await openDelete();
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
      await tester.pumpAndSettle();
      expect(repository.deletes, 2);
      expect((await repository.loadMessages()).single.id, 'keep');
      expect(find.text('Un paso a la vez'), findsNothing);
      expect(remove, findsNothing);
      expect(find.text('Sigo avanzando'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
