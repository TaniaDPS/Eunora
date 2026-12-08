import 'package:eunora/core/api/api_client.dart' show Json;
import 'package:eunora/features/messages_interventions/domain/messages_interventions.dart';
import 'package:eunora/features/messages_interventions/domain/pause_history.dart';
import 'package:eunora/features/messages_interventions/pages/analytics_interventions_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_pause_executions_p11_test.dart' show PauseHarness;

class _Repository extends MessagesInterventionsRepository {
  _Repository(this.items);
  final List<EunoraIntervention> items;
  @override
  Future<List<EunoraIntervention>> loadInterventions() async => items;
  @override
  Future<List<EunoraMessage>> loadMessages() async => [];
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
  Future<void> updateIntervention(EunoraIntervention intervention) async {}
}

EunoraIntervention suggestion(
  String id,
  DateTime now, {
  EunoraInterventionStatus status = EunoraInterventionStatus.accepted,
  String? strategyName,
}) => EunoraIntervention(
  id: id,
  title: 'Sugerencia $id',
  status: status,
  occurredAt: now,
  respondedAt: now,
  strategyName: strategyName,
  durationMinutes: 0,
  reason: 'Prueba',
  response: status.label,
  result: '',
  usedInformation: [],
);

Json pause(
  String id,
  DateTime now, {
  String? link,
  String status = 'completed',
}) => {
  'id': id,
  'exercise_id': 'breathing',
  'intervention_id': link,
  'started_at': now.toIso8601String(),
  'ended_at': status == 'active' ? null : now.toIso8601String(),
  'status': status,
  'effective_seconds': status == 'active' ? null : 120,
};

void main() {
  final now = DateTime(2026, 12, 7, 14);
  test('ANA05 displays the actual three-choice pause response', () {
    for (final (value, label) in <(Object?, String)>[
      (5, 'Sí'),
      (3, 'Más o menos'),
      (1, 'No'),
      (2, 'Valoración anterior'),
      (4, 'Valoración anterior'),
      (null, 'Sin respuesta'),
      (0, 'Sin respuesta'),
    ]) {
      final entry = PauseHistoryEntry(
        pause: {
          ...pause('a', now),
          'result': {'perceived_helpfulness': value},
        },
      );
      expect(entry.helpfulnessLabel, label);
    }
    expect(
      PauseHistoryEntry(pause: pause('a', now)).helpfulnessLabel,
      'Sin respuesta',
    );
  });

  test('ANA05 deduplicates execution IDs and linked suggestions without merging separate pauses', () {
    final linked = pause('linked', now, link: 'a');
    final history = PauseHistory(
      [
        suggestion('a', now),
        suggestion('b', now),
        suggestion('c', now, status: EunoraInterventionStatus.pending),
      ],
      [
        linked,
        linked,
        pause('own', now),
        pause('abandoned', now, link: 'a', status: 'abandoned'),
        pause('active', now, status: 'active'),
      ],
    );
    expect(
      history.entries.map((e) => e.id),
      unorderedEquals(['linked', 'own', 'abandoned', 'active', 'b', 'c']),
    );
    expect(history.filtered(1), hasLength(4));
    expect(history.filtered(2), hasLength(4));
    expect(history.suggested(now), 3);
    expect(history.accepted(now), 2);
    expect(history.completed(now), 2);
    expect(
      history.entries.singleWhere((e) => e.id == 'b').status,
      'Aceptada, sin pausa registrada',
    );
    expect(
      history.entries.singleWhere((e) => e.id == 'own').origin,
      'Por mi cuenta',
    );
    expect(
      history.entries.singleWhere((e) => e.id == 'linked').origin,
      'Desde una sugerencia',
    );
  });

  test(
    'ANA05 retains a linked execution even if its suggestion is unavailable',
    () {
      final history = PauseHistory([], [pause('a', now, link: 'missing')]);
      expect(history.filtered(2).single.origin, 'Desde una sugerencia');
      expect(history.completed(now), 1);
      expect(history.accepted(now), 0);
    },
  );

  test('P2 separates voluntary suggestions without losing linked history', () {
    final history = PauseHistory(
      [
        suggestion('auto', now, strategyName: 'rules'),
        suggestion('manual', now, strategyName: 'user_requested'),
        suggestion('demo', now, strategyName: 'defense_demo'),
      ],
      [pause('linked', now, link: 'manual')],
    );
    expect(history.suggested(now), 1);
    expect(history.accepted(now), 1);
    expect(history.requested(now), 1);
    expect(history.requestedAccepted(now), 1);
    expect(history.completed(now), 1);
    expect(
      history.filtered(2).map((entry) => entry.origin),
      unorderedEquals([
        'Sugerencia automática',
        'Sugerencia voluntaria',
        'Demostración',
      ]),
    );
  });

  test('ANA05 uses finish and response dates for weekly counts', () {
    final older = DateTime(2026, 12, 6, 23);
    final history = PauseHistory(
      [
        EunoraIntervention(
          id: 'a',
          title: 'Sugerencia',
          status: EunoraInterventionStatus.accepted,
          occurredAt: older,
          respondedAt: now,
          durationMinutes: 0,
          reason: '',
          response: '',
          result: '',
          usedInformation: [],
        ),
      ],
      [
        {...pause('finished', older), 'ended_at': now.toIso8601String()},
        pause('previous', older),
      ],
    );
    expect(history.suggested(now), 0);
    expect(history.accepted(now), 1);
    expect(history.completed(now), 1);
  });

  testWidgets(
    'ANA05 voluntary and linked pauses appear once, with independent counts and detail',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final h = PauseHarness();
      await h.connect();
      final today = DateTime.now();
      h.server.rows['own'] = pause('own', today);
      h.server.rows['linked'] = {
        ...pause('linked', today, link: 'a'),
        'result': {'perceived_helpfulness': 5},
      };
      final repository = _Repository([
        suggestion('a', today),
        suggestion('b', today),
      ]);
      addTearDown(repository.dispose);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsInterventionsPage(
            repository: repository,
            pauseExecutions: h.pauses,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final own = find.byKey(const ValueKey('pause_card_own'));
      final linked = find.byKey(const ValueKey('pause_card_linked'));
      expect(own, findsOneWidget);
      expect(linked, findsOneWidget);
      expect(find.byKey(const ValueKey('intervention_card_a')), findsNothing);
      expect(find.byKey(const ValueKey('intervention_card_b')), findsOneWidget);
      expect(find.text('Por mi cuenta'), findsOneWidget);
      expect(find.text('Desde una sugerencia'), findsNWidgets(2));
      for (final key in ['suggested', 'accepted', 'completed']) {
        expect(
          tester.widget<Text>(find.byKey(ValueKey('history_count_$key'))).data,
          '2',
        );
      }
      await tester.ensureVisible(own);
      await tester.tap(own);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('pause_history_helpfulness')),
            )
            .data,
        'Sin respuesta',
      );
      await tester.ensureVisible(find.text('Cerrar'));
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('interventions_filter_1')),
      );
      await tester.tap(find.byKey(const ValueKey('interventions_filter_1')));
      await tester.pumpAndSettle();
      expect(own, findsOneWidget);
      expect(linked, findsOneWidget);
      expect(find.byKey(const ValueKey('intervention_card_b')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('interventions_filter_2')));
      await tester.pumpAndSettle();
      expect(own, findsNothing);
      expect(linked, findsOneWidget);
      await tester.ensureVisible(linked);
      await tester.tap(linked);
      await tester.pumpAndSettle();
      final detail = find.byKey(const ValueKey('pause_history_detail'));
      expect(
        find.descendant(of: detail, matching: find.text('Duración')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detail, matching: find.text('2 min 0 s')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detail, matching: find.text('¿Te resultó útil?')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('pause_history_helpfulness')),
            )
            .data,
        'Sí',
      );
      expect(find.textContaining('5/5'), findsNothing);
      expect(find.text('Ver sugerencia original'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
