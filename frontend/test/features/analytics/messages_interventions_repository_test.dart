import 'package:flutter_test/flutter_test.dart';
import 'package:eunora/features/messages_interventions/messages_interventions.dart';

void main() {
  test(
    'los mensajes activos se pueden actualizar en el repositorio compartido',
    () async {
      final repository = DemoMessagesInterventionsRepository();
      final initial = await repository.loadMessages();
      expect(initial.length, 4);
      await repository.setMessageActive(
        messageId: initial.first.id,
        active: false,
      );
      final updated = await repository.loadMessages();
      expect(updated.first.active, isFalse);
    },
  );

  test('el detalle permite actualizar el estado de una intervención', () async {
    final repository = DemoMessagesInterventionsRepository();
    final item = (await repository.loadInterventions()).first;
    await repository.updateIntervention(
      item.copyWith(status: EunoraInterventionStatus.accepted),
    );
    expect(
      (await repository.loadInterventions()).first.status,
      EunoraInterventionStatus.accepted,
    );
  });
}
