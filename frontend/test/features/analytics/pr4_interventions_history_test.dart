import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestInterventionsRepository extends MessagesInterventionsRepository {
  _TestInterventionsRepository(this.items);

  final List<EunoraIntervention> items;

  @override
  Future<List<EunoraMessage>> loadMessages() async => const [];

  @override
  Future<void> saveMessage(EunoraMessage message) async {}

  @override
  Future<void> deleteMessage(String messageId) async {}

  @override
  Future<void> setMessageActive({
    required String messageId,
    required bool active,
  }) async {}

  @override
  Future<List<EunoraIntervention>> loadInterventions() async => items;

  @override
  Future<void> updateIntervention(EunoraIntervention intervention) async {}
}

EunoraIntervention _item({
  required String id,
  required DateTime occurredAt,
  required EunoraInterventionStatus status,
}) => EunoraIntervention(
  id: id,
  title: 'Pausa $id',
  status: status,
  occurredAt: occurredAt,
  durationMinutes: 5,
  reason: 'Prueba',
  response: 'Prueba',
  result: 'Prueba',
  usedInformation: const [],
);

void main() {
  testWidgets(
    'El resumen y las fechas de intervenciones respetan el calendario',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      final older = today.subtract(const Duration(days: 30));
      final items = [
        _item(
          id: 'today',
          occurredAt: DateTime(today.year, today.month, today.day, 9, 15),
          status: EunoraInterventionStatus.completed,
        ),
        _item(
          id: 'yesterday',
          occurredAt: DateTime(
            yesterday.year,
            yesterday.month,
            yesterday.day,
            10,
            30,
          ),
          status: EunoraInterventionStatus.postponed,
        ),
        _item(
          id: 'older',
          occurredAt: DateTime(older.year, older.month, older.day, 14, 45),
          status: EunoraInterventionStatus.rejected,
        ),
      ];
      final weekStart = DateTime(
        today.year,
        today.month,
        today.day - (today.weekday - DateTime.monday),
      );
      final expectedThisWeek = items.where((item) {
        final occurredAt = item.occurredAt.toLocal();
        final date = DateTime(
          occurredAt.year,
          occurredAt.month,
          occurredAt.day,
        );
        return !date.isBefore(weekStart) && !date.isAfter(today);
      }).length;
      final olderLabel =
          '${older.day.toString().padLeft(2, '0')}/'
          '${older.month.toString().padLeft(2, '0')}/${older.year}';

      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsInterventionsPage(
            repository: _TestInterventionsRepository(items),
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('history_count_suggested')))
            .data,
        '$expectedThisWeek',
      );
      expect(find.text('Hoy · 09:15'), findsOneWidget);
      expect(find.text('Ayer · 10:30'), findsOneWidget);
      expect(find.text('$olderLabel · 14:45'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
