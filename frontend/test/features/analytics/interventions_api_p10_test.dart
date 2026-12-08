import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:eunora/features/messages_interventions/widgets/intervention_inbox.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_interventions_p10_test.dart'
    show InterventionHarness, interventionId;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<InterventionHarness> detail(WidgetTester tester) async {
    final h = InterventionHarness();
    await h.start();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsInterventionDetailPage(
          intervention: (await h.repository.loadInterventions()).single,
          repository: h.repository,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    return h;
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final target = find.byKey(Key(key));
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'pending suggestion shows primary actions and keeps the others in a sheet',
    (tester) async {
      final h = await detail(tester);
      expect(
        find.byKey(const Key('intervention-action-accepted')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('intervention-action-postponed')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('intervention-action-rejected')),
        findsNothing,
      );
      expect(
        tester.getSize(find.byKey(const Key('intervention-action-accepted'))),
        tester.getSize(find.byKey(const Key('intervention-action-postponed'))),
      );
      expect(
        tester.getSize(find.byKey(const Key('intervention-action-postponed'))),
        tester.getSize(find.byKey(const Key('intervention-other-actions'))),
      );
      expect(find.textContaining('Estrategia:'), findsNothing);
      await tap(tester, 'intervention-other-actions');
      expect(
        find.byKey(const Key('intervention-action-dismissed')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('intervention-action-rejected')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('intervention-action-intentionalUse')),
        findsOneWidget,
      );
      await tap(tester, 'intervention-action-intentionalUse');
      expect(h.server.events.single['action'], 'intentional_use');
      expect(find.byKey(const Key('intervention-other-actions')), findsNothing);
    },
  );

  testWidgets(
    'acceptance and persisted feedback do not simulate exercise completion',
    (tester) async {
      final h = await detail(tester);
      await tap(tester, 'intervention-action-accepted');
      expect(h.server.events.single['action'], 'accepted');
      expect(find.textContaining('Aceptaste la sugerencia'), findsOneWidget);
      expect(find.byKey(const Key('intervention-other-actions')), findsNothing);
      expect(
        find.byKey(const Key('intervention-action-accepted')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('intervention_used_information')),
        findsOneWidget,
      );
      expect(find.text('Ver historial'), findsNothing);
      await tap(tester, 'intervention-feedback-incorrect');
      expect(find.text('No correspondía'), findsOneWidget);
      expect(h.server.feedback!['false_positive'], isTrue);
      expect(h.server.events, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsInterventionDetailPage(
            intervention: (await h.repository.loadInterventions()).single,
            repository: h.repository,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('intervention-feedback-incorrect')),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byKey(const Key('intervention-feedback-useful'))),
        tester.getSize(
          find.byKey(const Key('intervention-feedback-incorrect')),
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'lost acknowledgement exposes retry and reuses the stored response',
    (tester) async {
      final h = await detail(tester);
      h.server.loseResponse = true;
      await tap(tester, 'intervention-other-actions');
      await tap(tester, 'intervention-action-dismissed');
      expect(find.byKey(const Key('intervention-retry')), findsOneWidget);
      await tap(tester, 'intervention-retry');
      expect(h.server.responseBodies[0], h.server.responseBodies[1]);
      expect(h.server.events, hasLength(1));
      expect(find.byKey(const Key('intervention-retry')), findsNothing);
    },
  );

  testWidgets(
    'future postponement disables every response until refreshed after due time',
    (tester) async {
      final h = await detail(tester);
      await tap(tester, 'intervention-action-postponed');
      for (final action in [
        'accepted',
        'postponed',
        'dismissed',
        'rejected',
        'intentionalUse',
      ]) {
        expect(find.byKey(Key('intervention-action-$action')), findsNothing);
      }
      expect(find.byKey(const Key('intervention-other-actions')), findsNothing);
      expect(find.textContaining('Pospuesta hasta'), findsOneWidget);
      h.server.rows[interventionId]!['postponed_until'] = DateTime.now()
          .subtract(const Duration(seconds: 1))
          .toUtc()
          .toIso8601String();
      final refresh = find.text('Actualizar sugerencia');
      await tester.ensureVisible(refresh);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('intervention-action-accepted')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'history filters preserve dismissed, rejected and intentional use separately',
    (tester) async {
      final h = InterventionHarness();
      await h.start();
      final states = ['accepted', 'dismissed', 'rejected', 'intentional_use'];
      h.server.rows.clear();
      for (var i = 0; i < states.length; i++) {
        final id = '00000000-0000-4000-8000-00000000083$i';
        h.server.rows[id] = h.server.row(id, status: states[i]);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsInterventionsPage(
            repository: h.repository,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'interventions_filter_1');
      expect(find.text('Aún no tienes pausas registradas.'), findsOneWidget);
      await tap(tester, 'interventions_filter_2');
      for (final suffix in ['0', '1', '2', '3']) {
        expect(
          find.byKey(
            Key('intervention_card_00000000-0000-4000-8000-00000000083$suffix'),
          ),
          findsOneWidget,
        );
      }
      for (final label in [
        'Aceptada, sin pausa registrada',
        'Descartada',
        'Rechazada',
        'Uso intencional',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byKey(const Key('interventions_filter_3')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'in-app delivery uses server deliverability and hides in background',
    (tester) async {
      final h = InterventionHarness();
      await h.start();
      h.server.deliverable = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InterventionInbox(
              repository: h.repository,
              onTabSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('intervention-inbox-open')), findsNothing);
      h.server.deliverable = true;
      h.repository.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('intervention-inbox-open')), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('intervention-inbox-open')), findsNothing);
      final before = h.server.requests.length;
      await tester.pump(const Duration(minutes: 1));
      expect(h.server.requests.length, before);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('intervention-inbox-open')), findsOneWidget);
      h.server.deliverable = false;
      await tap(tester, 'intervention-inbox-open');
      expect(find.byKey(const Key('intervention-inbox-open')), findsNothing);
      expect(
        find.byKey(const Key('intervention-action-accepted')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
