import 'dart:async';
import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_context_support.dart';
import 'package:eunora/core/api/api_focus_preparation.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/focus/pages/prepare_focus_page.dart';
import 'package:eunora/features/goals/data/shared_goals_repository.dart';
import 'package:eunora/features/messages_interventions/widgets/context_support_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

const messageIds = [
  '00000000-0000-4000-8000-000000000001',
  '00000000-0000-4000-8000-000000000002',
];

class SupportHarness {
  SupportHarness({
    String base = 'http://support/api/v1',
    this.profile = 'profile',
  }) {
    final transport = ApiTransport(
      baseUrl: base,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/sessions/anonymous')) {
          return reply({'profile_id': profile});
        }
        if (request.url.path.endsWith('/sessions/me')) {
          return reply({'id': profile});
        }
        if (!request.url.path.endsWith('/support/context')) {
          throw StateError('Unexpected ${request.url}');
        }
        if (offline) throw http.ClientException('offline');
        final body = jsonDecode(request.body) as Json;
        await beforeReply?.call();
        final selected = enabled
            ? messageIds
                  .where(
                    (id) =>
                        !(body['excluded_message_ids'] as List).contains(id),
                  )
                  .firstOrNull
            : null;
        return reply({
          'message_origin': 'user',
          'message': selected == null
              ? null
              : {
                  'id': selected,
                  'active': true,
                  'content': 'Mi mensaje $selected',
                  'triggers': ['start', 'intervention', 'intention_deviation'],
                },
          'message_trigger': selected == null ? null : body['trigger'],
          'message_reason': enabled ? 'general' : 'preferences_disabled',
          'max_messages_per_24_hours': limit,
          'recommendation': {
            'origin': 'rules',
            'version': 'support-rules-v1',
            'source': 'focus_events',
            'sample_size': evidence ? 3 : 0,
            'observed_days': evidence ? 2 : 0,
            'focus_minutes': evidence ? 25 : null,
            'break_minutes': evidence ? 5 : null,
            'reason': evidence
                ? 'Regla descriptiva de sesiones registradas; no demuestra una duración óptima.'
                : 'Faltan registros suficientes para proponer una duración.',
          },
        });
      }),
    );
    api = ApiClient(transport, AnonymousSessions(transport, credentials));
    support = ApiContextSupport(api, now: () => clock);
  }
  final String profile;
  final requests = <http.Request>[];
  final credentials = MemoryCredentials();
  DateTime clock = DateTime.utc(2026, 11, 10, 12);
  bool enabled = true, evidence = false, offline = false;
  int limit = 4;
  FutureOr<void> Function()? beforeReply;
  late final ApiClient api;
  late final ApiContextSupport support;
  http.Response reply(Json data) => http.Response(
    jsonEncode(data),
    200,
    headers: {'content-type': 'application/json'},
  );

  ApiFocusPreparationRepository preparation() {
    final tasks = InMemoryFocusTaskCompletionStore();
    return ApiFocusPreparationRepository(
      api,
      LocalContent(api),
      SharedGoalsRepository(taskCompletionStore: tasks),
      tasks,
      support: support,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'concurrent selections reserve different messages and survive restart',
    () async {
      final h = SupportHarness();
      await h.api.sessions.connect();
      final result = await Future.wait([
        h.support.load(trigger: 'start'),
        h.support.load(trigger: 'start'),
      ]);
      expect(result.map((r) => r.message).toSet(), hasLength(2));
      expect(result.every((r) => r.message != null), true);
      final restored = SupportHarness();
      await restored.api.sessions.connect();
      expect((await restored.support.load(trigger: 'start')).message, isNull);
      restored.clock = restored.clock.add(const Duration(hours: 25));
      expect(
        (await restored.support.load(trigger: 'start')).message,
        isNotNull,
      );
    },
  );

  test(
    'frequency cap persists and does not infer consent or send personal notes',
    () async {
      final h = SupportHarness()..limit = 1;
      await h.api.sessions.connect();
      final repository = h.preparation();
      await repository.saveMessage(message: 'NOTA LOCAL PRIVADA');
      final prepared = await repository.load();
      expect(prepared.personalMessage, 'NOTA LOCAL PRIVADA');
      expect(prepared.contextMessage, isNotNull);
      expect(prepared.suggestedFocusMinutes, isNull);
      expect(prepared.suggestedBreakMinutes, isNull);
      final next = await h.support.load(trigger: 'start');
      expect(next.message, isNull);
      expect(next.messageReason, 'local_frequency_limit');
      expect(
        h.requests.any((r) => r.body.contains('NOTA LOCAL PRIVADA')),
        false,
      );
      expect(h.requests.any((r) => r.url.path.contains('consent')), false);
      expect(
        h.requests.where((r) => r.url.path.endsWith('/support/context')).every((
          r,
        ) {
          final body = jsonDecode(r.body) as Json;
          return body.keys.every(
            [
              'trigger',
              'goal_id',
              'intervention_id',
              'excluded_message_ids',
            ].contains,
          );
        }),
        true,
      );
    },
  );

  test('reservations are isolated by API and profile', () async {
    for (final h in [
      SupportHarness(),
      SupportHarness(base: 'http://other/api/v1'),
      SupportHarness(profile: 'other'),
    ]) {
      await h.api.sessions.connect();
      final result = await h.support.load(trigger: 'start');
      expect(result.message, contains(messageIds.first));
    }
  });

  test(
    'an absent message preserves the actual disabled-preference reason',
    () async {
      final h = SupportHarness()
        ..enabled = false
        ..limit = 0;
      await h.api.sessions.connect();
      final result = await h.support.load(trigger: 'start');
      expect(result.message, isNull);
      expect(result.messageReason, 'preferences_disabled');
    },
  );

  test(
    'a profile change in flight cannot reserve or display the former message',
    () async {
      final h = SupportHarness();
      await h.api.sessions.connect();
      h.beforeReply = () {
        h.credentials.value = jsonEncode({
          'token': 'other',
          'profile_id': 'other',
        });
      };
      await expectLater(
        h.support.load(trigger: 'start'),
        throwsA(isA<SessionRecoveryException>()),
      );
      expect(
        (await SharedPreferences.getInstance()).getKeys().where(
          (key) => key.endsWith('support.deliveries'),
        ),
        isEmpty,
      );
    },
  );

  test(
    'intervention requests use their own real source and keep rule provenance',
    () async {
      final h = SupportHarness()..evidence = true;
      await h.api.sessions.connect();
      final result = await h.support.load(
        trigger: 'intervention',
        interventionId: messageIds.last,
      );
      final body = jsonDecode(h.requests.last.body) as Json;
      expect(body['intervention_id'], messageIds.last);
      expect(body.containsKey('goal_id'), false);
      expect(result.messageTrigger, 'intervention');
      expect(result.sampleSize, 3);
      expect(result.focusMinutes, 25);
      expect(result.reason, contains('no demuestra'));
    },
  );

  testWidgets(
    'context card at 320px separates personal text, rule and missing evidence',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final h = SupportHarness();
      await h.api.sessions.connect();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ContextSupportCard(
                repository: h.support,
                trigger: 'start',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tu mensaje personal'), findsOneWidget);
      expect(find.text('Sugerencia por reglas'), findsOneWidget);
      expect(find.textContaining('Faltan registros'), findsOneWidget);
      expect(find.textContaining('Pausa opcional:'), findsNothing);
      expect(tester.takeException(), isNull);
      h.enabled = false;
      h.support.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Tu mensaje personal'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('support failure can be retried without showing stale content', (
    tester,
  ) async {
    final h = SupportHarness()..offline = true;
    await h.api.sessions.connect();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContextSupportCard(
            repository: h.support,
            trigger: 'start',
            messageOnly: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tu mensaje personal'), findsNothing);
    h.offline = false;
    await tester.tap(find.text('Actualizar apoyo contextual'));
    await tester.pumpAndSettle();
    expect(find.text('Tu mensaje personal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'preparation resumes through the serialized API selector with one new reservation',
    (tester) async {
      final h = SupportHarness();
      await h.api.sessions.connect();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraPrepareFocusPage(
            repository: h.preparation(),
            selectedActivity: null,
            eligibleActivities: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mi mensaje ${messageIds.first}'), findsOneWidget);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(find.text('Mi mensaje ${messageIds.first}'), findsNothing);
      h.evidence = true;
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.text('Mi mensaje ${messageIds.last}'), findsOneWidget);
      expect(
        find.text(
          'Sugerencia orientativa: 25 min de enfoque + 5 min de descanso',
        ),
        findsOneWidget,
      );
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      h.enabled = false;
      h.evidence = false;
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.text('Tu mensaje personal'), findsNothing);
      expect(
        find.text(
          'Sugerencia orientativa: 25 min de enfoque + 5 min de descanso',
        ),
        findsNothing,
      );
      expect(
        find.text('Aún no hay suficiente historial para sugerir una duración'),
        findsOneWidget,
      );
      final storage = await SharedPreferences.getInstance();
      final key = storage.getKeys().singleWhere(
        (k) => k.endsWith('support.deliveries'),
      );
      final reservations = jsonDecode(storage.getString(key)!) as List;
      expect(reservations.map((r) => r['id']).toList(), messageIds);
      expect(
        h.requests.where((r) => r.url.path.endsWith('/support/context')),
        hasLength(3),
      );
      expect(
        h.requests.any((r) => r.url.path.contains('focus-sessions')),
        false,
      );
      final observer = tester.state(
        find.byType(EunoraPrepareFocusPage),
      ) as WidgetsBindingObserver;
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.removeObserver(observer), false);
      h.support.refresh();
      await tester.pumpAndSettle();
      expect(
        h.requests.where((r) => r.url.path.endsWith('/support/context')),
        hasLength(3),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'preparation without evidence keeps presets and local text at 320px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final h = SupportHarness();
      await h.api.sessions.connect();
      final repository = h.preparation();
      await repository.saveMessage(message: 'NOTA LOCAL PRIVADA');
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraPrepareFocusPage(
            repository: repository,
            selectedActivity: null,
            eligibleActivities: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Aún no hay suficiente historial para sugerir una duración'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Sugerencia orientativa: 30 min de enfoque + 10 min de descanso',
        ),
        findsNothing,
      );
      expect(find.text('Tu mensaje personal'), findsOneWidget);
      expect(find.textContaining('30 min + 10 min'), findsWidgets);
      expect(
        h.requests.any((r) => r.body.contains('NOTA LOCAL PRIVADA')),
        false,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
