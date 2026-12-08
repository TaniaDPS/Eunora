import 'dart:async';
import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_focus_sessions.dart';
import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/core/reminders/android_reminders.dart';
import 'package:eunora/core/reminders/local_reminders.dart';
import 'package:eunora/core/reminders/reminder_plan.dart';
import 'package:eunora/core/reminders/intervention_delivery.dart';
import 'package:eunora/core/reminders/reminder_widgets.dart';
import 'package:eunora/features/intentions/domain/intention_catalog.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/focus/pages/prepare_focus_page.dart';
import 'package:eunora/features/goals/data/shared_goals_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;
import 'api_focus_sessions_test.dart' show FocusHarness, FocusServer, focusPlan;
import '../features/focus/prepare_focus_lifecycle_test.dart'
    show PendingPreparationRepository;

final instant = DateTime.utc(2026, 11, 11, 12);
const suggestionId = '86b28409-1e62-4f87-a42b-e51675891af0';
Json preferences() => {
  'notifications_enabled': true,
  'suggestions_enabled': true,
  'intention_deviation_enabled': true,
  'support_style': 'brief',
  'max_per_24_hours': 4,
  'time_zone': 'UTC',
  'quiet_start': null,
  'quiet_end': null,
  'paused_until': null,
};
Json processing({bool current = true, DateTime? at}) => {
  'consent_type': 'usage_metrics_processing',
  'is_active': true,
  'is_current': current,
  'occurred_at': (at ?? instant.subtract(const Duration(hours: 2)))
      .toIso8601String(),
};
Json agendaItem({
  String clock = '13:00:00',
  String zone = 'UTC',
  bool completed = false,
}) => {
  'id': 'activity',
  'scheduled_date': '2026-11-11',
  'start_time': clock,
  'time_zone': zone,
  'completed_at': completed ? instant.toIso8601String() : null,
};
Json day({Json? item}) => {
  'date': '2026-11-11',
  'scheduled_items': [item ?? agendaItem()],
  'scheduled_habits': [
    {
      'id': 'habit',
      'scheduled_time': '14:00:00',
      'time_zone': 'UTC',
      'completed_on_date': false,
    },
  ],
  'totals': {'scheduled_items': 1, 'scheduled_habits': 1},
};
Json intervention({String status = 'pending'}) => {
  'id': suggestionId,
  'status': status,
  'generated_at': instant
      .subtract(const Duration(minutes: 1))
      .toIso8601String(),
  'postponed_until': instant.add(const Duration(minutes: 15)).toIso8601String(),
};
Json eligibleIntervention() {
  final row = intervention();
  final due = DateTime.parse(row['generated_at'] as String);
  return {
    ...row,
    'delivery': {
      'contract_version': 'intervention-delivery-v1',
      'channel': 'android',
      'occurrence_key':
          'intervention:$suggestionId:${due.millisecondsSinceEpoch}',
      'checked_at': instant.toIso8601String(),
      'expires_at': instant.add(const Duration(seconds: 60)).toIso8601String(),
    },
  };
}

Json plan({
  Json? pref,
  Json? choice,
  List<Json>? days,
  List<Json>? interventions,
  Json? consent,
  Json? focus,
}) => reminderPlan(
  owner: 'http://server/api/v1#profile',
  now: instant,
  preferences: pref ?? preferences(),
  choices: {...reminderDefaults, ...?choice},
  days: days ?? [day()],
  interventions: interventions ?? [intervention()],
  consents: [consent ?? processing()],
  focus: focus,
);
List<Json> items(Json value) => (value['items'] as List).cast<Json>();

class RecordingReminders extends AndroidReminders {
  Future<void> Function()? beforeReplace;
  final calls = <String>[];
  final snapshots = <Json>[];
  final previewKeys = <String>[];
  Json? current;
  String permission = 'granted';
  bool headsUp = false;
  @override
  Future<Json> invoke(String method, [Json? arguments]) async {
    calls.add(method);
    if (method == 'replace') {
      await beforeReplace?.call();
      current = arguments;
      snapshots.add(arguments!);
    }
    if (method == 'clear') current = null;
    if (method == 'testIntervention') {
      previewKeys.add(arguments?['notification_copy'] as String);
      return {'posted': permission == 'granted'};
    }
    if (method == 'deliveryClock') {
      return {'elapsed_ms': 1000, 'wall_ms': instant.millisecondsSinceEpoch};
    }
    if (method == 'authorized') {
      return {
        'items': current?['owner'] == arguments?['owner']
            ? {
                for (final item in items(current!))
                  item['key'] as String: item['at_ms'] as int,
              }
            : <String, int>{},
      };
    }
    return {
      'permission': permission,
      'intervention_heads_up': permission == 'granted' && headsUp,
    };
  }
}

class ReminderServer {
  ReminderServer({
    this.base = 'http://reminders/api/v1',
    this.profile = 'profile',
  }) {
    transport = ApiTransport(
      baseUrl: base,
      client: MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        http.Response reply(Object? data, [int code = 200]) => http.Response(
          jsonEncode(data),
          code,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
        if (path.endsWith('/sessions/anonymous')) {
          return reply({'profile_id': profile});
        }
        if (path.endsWith('/sessions/me') && request.method == 'GET') {
          return reply({'id': profile});
        }
        if (offline) throw http.ClientException('offline');
        if (path.endsWith('/usage-metrics')) return reply({}, 201);
        if (path.endsWith('/intervention-preferences')) return reply(pref);
        if (path.endsWith('/guiding-intentions/current')) {
          return reply({
            'area': 'social_media',
            'statement_kind': 'preset',
            'statement_key': 'eunora.social_media.mindful_use.v1',
          });
        }
        if (path.endsWith('/privacy/consents')) {
          await beforeConsents?.call();
          return reply([consent]);
        }
        if (path.endsWith('/agenda/range')) {
          return reply({
            'days': [day(item: item)],
          });
        }
        if (path.endsWith('/interventions')) {
          await beforeInterventions?.call();
          // This fake server also runs during WidgetTester.pump. Validate
          // the wire contract without entering Flutter's guarded test API
          // from a concurrently executing network callback.
          if (request.url.queryParameters['deliverable_only'] != 'true' ||
              request.url.queryParameters['delivery_channel'] != 'android') {
            throw StateError(
              'Missing Android delivery authorization parameters',
            );
          }
          return reply(consent['is_current'] == true ? [intervention()] : []);
        }
        if (path.endsWith('/interventions/$suggestionId')) {
          // This fake server also runs during WidgetTester.pump. Validate
          // the wire contract without entering Flutter's guarded test API
          // from a concurrently executing network callback.
          if (request.url.queryParameters['deliverable_only'] != 'true' ||
              request.url.queryParameters['delivery_channel'] != 'android') {
            throw StateError(
              'Missing Android delivery authorization parameters',
            );
          }
          return reply(eligibleIntervention());
        }
        if (request.method == 'PATCH' &&
            path.endsWith('/agenda/items/activity')) {
          expect(
            native.current,
            isNull,
            reason: 'Cancel before changing server state',
          );
          await beforePatch?.call();
          item = agendaItem(completed: true);
          return reply(item);
        }
        if (path.endsWith('/sessions/me') && request.method == 'DELETE') {
          expect(native.current, isNull);
          return reply(null);
        }
        if (path.endsWith('/privacy/consent-events') ||
            (path.endsWith('/profiles/me') && request.method == 'DELETE')) {
          expect(native.current, isNull);
          await beforeConsentWrite?.call();
          consent = processing(current: false);
          return reply({});
        }
        throw StateError('Unexpected request ${request.method} $path');
      }),
    );
    api = ApiClient(
      transport,
      AnonymousSessions(transport, MemoryCredentials()),
    );
    final focus = ApiFocusSessions(
      api,
      LocalContent(api),
      SharedGoalsRepository(
        taskCompletionStore: InMemoryFocusTaskCompletionStore(),
      ),
      InMemoryFocusTaskCompletionStore(),
    );
    controller = LocalReminders(
      api,
      focus,
      platform: native,
      focusNotice: (method, [arguments]) async => {'supported': false},
      now: () => instant,
    );
  }
  final String base, profile;
  late final ApiTransport transport;
  late final ApiClient api;
  late final LocalReminders controller;
  final native = RecordingReminders();
  final requests = <http.Request>[];
  Json pref = preferences(), consent = processing(), item = agendaItem();
  bool offline = false;
  Future<void> Function()? beforeInterventions;
  Future<void> Function()? beforePatch;
  Future<void> Function()? beforeConsents;
  Future<void> Function()? beforeConsentWrite;
  Future<void> start() async {
    await api.sessions.connect();
    controller.attach();
    await controller.refresh();
  }
}

void main() {
  test('no interventions can be scheduled from legacy history', () {
    final result = plan(
      interventions: [
        {...intervention(), 'strategy_version': 'rules-general-v1'},
        {
          ...intervention(status: 'postponed'),
          'reason_code': 'rest_usage_minimum_reached',
        },
        {...intervention(), 'id': 'legacy'},
      ],
    );
    final keys = items(result).map((row) => row['key'] as String);
    expect(keys.any((key) => key.startsWith('intervention:legacy:')), isFalse);
    expect(
      keys.any((key) => key.startsWith('intervention:$suggestionId:')),
      isFalse,
    );
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('all 15 presets and five areas select only known notification copy', () {
    final row = eligibleIntervention();
    for (final area in intentionApiAreas.entries) {
      for (final key in intentionPresetKeys[area.key]!) {
        expect(
          interventionNotificationCopy(row, {
            'area': area.value,
            'statement_kind': 'preset',
            'statement_key': key,
          }),
          key,
        );
      }
      expect(
        interventionNotificationCopy(row, {
          'area': area.value,
          'statement_kind': 'custom_local',
          'statement_key': 'private free text',
        }),
        area.value,
      );
    }
    expect(interventionNotificationCopy(row, null), 'generic');
    expect(
      interventionNotificationCopy(
        {...row, 'reason_code': 'recreational_daily_limit_reached'},
        {
          'area': 'rest',
          'statement_kind': 'preset',
          'statement_key': 'eunora.rest.make_space.v1',
        },
      ),
      'social_media',
    );
    expect(
      interventionNotificationCopy({
        ...row,
        'reason_code': 'rest_usage_minimum_reached',
      }, null),
      'rest',
    );
    expect(
      interventionNotificationCopy(row, {
        'area': 'rest',
        'statement_kind': 'preset',
        'statement_key': 'eunora.social_media.mindful_use.v1',
      }),
      'rest',
    );
  });

  test(
    'Android authorization uses individual occurrence and bounded lifetime',
    () {
      final row = eligibleIntervention();
      Json? item(Json value) => interventionDeliveryItem(
        value,
        id: suggestionId,
        startedElapsedMs: 1000,
        startedWallMs: instant.millisecondsSinceEpoch,
      );
      expect(item(row)?['delivery_deadline_elapsed_ms'], 61000);
      final requested = item({
        ...row,
        'strategy_name': 'user_requested',
        'reason_code': 'user_requested:eunora.rest.recover_energy.v1',
      });
      expect(requested?['user_requested'], isTrue);
      expect(requested?['notification_copy'], 'eunora.rest.recover_energy.v1');
      expect(item(row)?.containsKey('user_requested'), isFalse);
      expect(
        item({
          ...row,
          'reason_code': 'recreational_daily_limit_reached',
        })?['notification_reason'],
        'recreational_limit',
      );
      expect(
        item({
          ...row,
          'reason_code': 'rest_usage_minimum_reached',
        })?['notification_reason'],
        'rest_period',
      );
      expect(item({...row, 'delivery': null}), isNull);
      expect(item({...row, 'status': 'accepted'}), isNull);
      expect(item({...row, 'status': 'postponed'}), isNull);
      final delivery = row['delivery'] as Json;
      expect(
        item({
          ...row,
          'delivery': {...delivery, 'channel': 'in_app'},
        }),
        isNull,
      );
      expect(
        item({
          ...row,
          'delivery': {...delivery, 'occurrence_key': 'wrong'},
        }),
        isNull,
      );
      expect(
        item({
          ...row,
          'delivery': {...delivery, 'expires_at': instant.toIso8601String()},
        }),
        isNull,
      );
      expect(
        item({
          ...row,
          'delivery': {
            ...delivery,
            'expires_at': instant
                .add(const Duration(seconds: 61))
                .toIso8601String(),
          },
        }),
        isNull,
      );
    },
  );

  test(
    'recovery revalidates each suggestion before handing it to Android',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      final item = items(h.native.current!)
          .singleWhere((row) => row['kind'] == 'intervention');
      expect(item['intervention_id'], suggestionId);
      expect(item['notification_copy'], 'eunora.social_media.mindful_use.v1');
      expect(item['delivery_deadline_elapsed_ms'], 61000);
      expect(
        h.requests.any(
          (r) => r.url.path.endsWith('/interventions/$suggestionId'),
        ),
        isTrue,
      );
    },
  );

  test('daily reminders respect pending items and their switches', () {
    Json buildDaily({bool enabled = true, bool completed = false}) =>
        reminderPlan(
          owner: 'server#profile',
          now: instant,
          preferences: {
            ...preferences(),
            'quiet_start': '00:00:00',
            'quiet_end': '23:59:00',
          },
          choices: {
            ...reminderDefaults,
            'agenda': false,
            'daily_reminder_draft': {
              'habits_enabled': enabled,
              'habits_time': '13:00',
              'goals_enabled': enabled,
              'goals_time': '14:00',
            },
          },
          days: [
            {
              ...day(),
              'scheduled_habits': [
                {
                  'id': 'habit',
                  'is_active': true,
                  'completed_on_date': completed,
                  'scheduled_time': '15:00:00',
                  'time_zone': 'UTC',
                },
              ],
            },
          ],
          goals: [
            {
              'id': 'goal-without-tasks',
              'total_tasks': 0,
              'completed_at': completed ? instant.toIso8601String() : null,
            },
          ],
          interventions: [],
          consents: [],
        );

    final scheduled = items(buildDaily());

    expect(
      scheduled.map((item) => item['kind']),
      unorderedEquals(['habit', 'goal']),
    );
    expect(
      scheduled.singleWhere((item) => item['kind'] == 'habit')['at_ms'],
      DateTime.utc(2026, 11, 11, 13).millisecondsSinceEpoch,
    );
    expect(
      scheduled.singleWhere((item) => item['kind'] == 'goal')['at_ms'],
      DateTime.utc(2026, 11, 11, 14).millisecondsSinceEpoch,
    );
    expect(items(buildDaily(enabled: false)), isEmpty);
    expect(items(buildDaily(completed: true)), isEmpty);
  });

  test('agenda, daily habit and focus keep dates without scheduling historical suggestions', () {
    final value = plan(
      interventions: [
        intervention(),
        intervention(status: 'postponed'),
      ],
      focus: {
        'key': 'focus:session:0:work',
        'kind': 'focus',
        'at_ms': instant
            .add(const Duration(minutes: 25))
            .millisecondsSinceEpoch,
      },
    );
    expect(items(value).map((i) => i['kind']).toSet(), {
      'agenda',
      'habit',
      'focus',
    });
    expect(
      items(value).singleWhere((i) => i['kind'] == 'agenda')['at_ms'],
      DateTime.utc(2026, 11, 11, 12, 50).millisecondsSinceEpoch,
    );
    expect(
      items(plan()).map((i) => i['key']),
      items(plan()).map((i) => i['key']),
    );
    expect(jsonEncode(value), isNot(contains('title')));
  });

  test(
    'completed, archived, unscheduled and disabled occurrences are omitted',
    () {
      expect(
        items(
          plan(
            days: [
              {
                ...day(item: agendaItem(completed: true)),
                'scheduled_habits': [],
              },
            ],
            interventions: [],
          ),
        ),
        isEmpty,
      );
      expect(
        items(
          plan(
            days: [
              {
                ...day(
                  item: {
                    ...agendaItem(),
                    'archived_at': instant.toIso8601String(),
                  },
                ),
                'scheduled_habits': [],
              },
            ],
            interventions: [],
          ),
        ),
        isEmpty,
      );
      expect(
        items(plan(pref: {...preferences(), 'notifications_enabled': false})),
        isEmpty,
      );
      expect(
        items(
          plan(
            choice: {'agenda': false, 'habits': false, 'interventions': false},
          ),
        ),
        isEmpty,
      );
    },
  );

  test(
    'history never authorizes suggestions, regardless of reminder preferences',
    () {
      for (final kind in ['focus', 'rest']) {
        final focus = {
          'key': 'session:$kind',
          'kind': kind,
          'at_ms': instant
              .add(const Duration(minutes: 30))
              .millisecondsSinceEpoch,
        };

        final suggestions = [intervention(), intervention(status: 'postponed')];

        final withoutSilence = items(
          plan(focus: focus, interventions: suggestions),
        );

        expect(
          withoutSilence.map((item) => item['kind']),
          unorderedEquals(['agenda', 'habit', kind]),
        );

        final withSilence = items(
          plan(
            pref: {
              ...preferences(),
              'quiet_start': '11:00:00',
              'quiet_end': '03:00:00',
            },
            focus: focus,
            interventions: suggestions,
          ),
        );

        expect(
          withSilence.map((item) => item['kind']),
          unorderedEquals(['agenda', 'habit', kind]),
        );
      }

      for (final pref in [
        {
          ...preferences(),
          'paused_until': instant
              .add(const Duration(hours: 1))
              .toIso8601String(),
        },
        {...preferences(), 'suggestions_enabled': false},
        {...preferences(), 'intention_deviation_enabled': false},
        {...preferences(), 'support_style': 'disabled'},
        {...preferences(), 'max_per_24_hours': 0},
      ]) {
        expect(
          items(plan(pref: pref)).where((i) => i['kind'] == 'intervention'),
          isEmpty,
        );
      }
      expect(
        items(plan(consent: processing(current: false)))
            .where((i) => i['kind'] == 'intervention'),
        isEmpty,
      );
      expect(
        items(plan(consent: processing(at: instant)))
            .where((i) => i['kind'] == 'intervention'),
        isEmpty,
        reason: 'Renewing consent does not revive the previous queue',
      );
    },
  );

  test(
    'IANA zones retain the selected local time; DST gaps are not invented',
    () {
      final zoned = items(
        plan(
          days: [
            {
              ...day(item: agendaItem(zone: 'America/Santiago')),
              'scheduled_habits': [],
            },
          ],
          interventions: [],
        ),
      );
      expect(
        zoned.single['at_ms'],
        DateTime.utc(2026, 11, 11, 15, 50).millisecondsSinceEpoch,
      );
      final gap = reminderPlan(
        owner: 'owner',
        now: DateTime.utc(2026, 3, 8, 6),
        preferences: preferences(),
        choices: reminderDefaults,
        days: [
          {
            'date': '2026-03-08',
            'scheduled_items': [
              {
                ...agendaItem(zone: 'America/New_York', clock: '02:30:00'),
                'scheduled_date': '2026-03-08',
              },
            ],
          },
        ],
        interventions: [],
        consents: [],
      );
      expect(items(gap), isEmpty);
    },
  );

  test('native schedule is bounded and carries no personal text', () {
    final value = plan(
      days: [
        {
          ...day(),
          'scheduled_items': [
            for (var i = 0; i < 200; i++)
              {
                ...agendaItem(),
                'id': '$i',
                'title': 'PRIVATE',
                'notes': 'SECRET',
              },
          ],
        },
      ],
    );
    expect(items(value), hasLength(180));
    expect(jsonEncode(value), isNot(contains('PRIVATE')));
    expect(jsonEncode(value), isNot(contains('SECRET')));
  });

  test(
    'delayed past occurrence within grace period is preserved if authorized',
    () {
      final original = plan(
        days: [
          {...day(item: agendaItem(clock: '13:00:00')), 'scheduled_habits': []},
        ],
        interventions: [],
      );
      final scheduled = items(original).single;
      final scheduledTime = DateTime.fromMillisecondsSinceEpoch(
        scheduled['at_ms'] as int,
        isUtc: true,
      );

      // Simulated foreground refresh 10 minutes past the scheduled alarm time.
      final later = scheduledTime.add(const Duration(minutes: 10));
      final kept = reminderPlan(
        owner: 'http://server/api/v1#profile',
        now: later,
        preferences: preferences(),
        choices: reminderDefaults,
        days: [
          {...day(item: agendaItem(clock: '13:00:00')), 'scheduled_habits': []},
        ],
        interventions: [],
        consents: [processing()],
        authorized: {scheduled['key'] as String: scheduled['at_ms'] as int},
      );
      expect(items(kept).map((i) => i['key']), contains(scheduled['key']));

      // Unauthorized past occurrences or occurrences beyond 1 hour grace are not scheduled.
      final unauth = reminderPlan(
        owner: 'http://server/api/v1#profile',
        now: later,
        preferences: preferences(),
        choices: reminderDefaults,
        days: [
          {...day(item: agendaItem(clock: '13:00:00')), 'scheduled_habits': []},
        ],
        interventions: [],
        consents: [processing()],
        authorized: {},
      );
      expect(items(unauth), isEmpty);

      final expired = reminderPlan(
        owner: 'http://server/api/v1#profile',
        now: scheduledTime.add(const Duration(minutes: 61)),
        preferences: preferences(),
        choices: reminderDefaults,
        days: [
          {...day(item: agendaItem(clock: '13:00:00')), 'scheduled_habits': []},
        ],
        interventions: [],
        consents: [processing()],
        authorized: {scheduled['key'] as String: scheduled['at_ms'] as int},
      );
      expect(items(expired), isEmpty);
    },
  );

  test(
    'background service tick finds a new suggestion without a metric POST',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      h.pref = {...h.pref, 'notifications_enabled': false};
      await h.start();
      expect(h.native.current, isNull);
      h.controller.foreground = false;
      h.pref = preferences();
      await h.controller.backgroundTick();
      expect(
        items(h.native.current!).any((i) => i['kind'] == 'intervention'),
        isTrue,
      );
      expect(
        h.requests.any(
          (r) =>
              r.url.path.endsWith('/interventions/$suggestionId') &&
              r.url.queryParameters['delivery_channel'] == 'android',
        ),
        isTrue,
      );
      final reads = h.requests.length;
      await h.controller.backgroundTick();
      expect(h.requests.length, reads, reason: 'Background polling is bounded');
    },
  );

  test(
    'a background metric upload does not cancel a delivery GET already running',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      h.pref = {...h.pref, 'notifications_enabled': false};
      await h.start();
      h.controller.foreground = false;
      h.pref = preferences();
      final entered = Completer<void>(), release = Completer<void>();
      h.beforeInterventions = () async {
        if (!entered.isCompleted) entered.complete();
        await release.future;
      };
      final check = h.controller.backgroundTick();
      await entered.future;
      await h.api.request('POST', 'usage-metrics', body: {});
      // The normal debounce would have invalidated the original GET.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      release.complete();
      await check;
      expect(
        items(h.native.current!).any((i) => i['kind'] == 'intervention'),
        isTrue,
      );
    },
  );

  test('in-flight scheduling mutation blocks refresh from restoring stale schedule', () async {
    final h = ReminderServer();
    addTearDown(h.controller.dispose);
    await h.start();
    expect(h.native.current, isNotNull);

    // Mutate agenda while intercepting PATCH completion.
    final patchEntered = Completer<void>(), releasePatch = Completer<void>();
    h.beforePatch = () async {
      patchEntered.complete();
      await releasePatch.future;
    };

    // Before write executes, it clears native schedule.
    final patchFuture = h.api.request(
      'PATCH',
      'agenda/items/activity',
      body: {'is_completed': true},
    );
    await patchEntered.future;

    // While PATCH is in flight, native schedule must be null and a periodic refresh must not reinstall it.
    expect(h.native.current, isNull);
    await h.controller.refresh();
    expect(h.native.current, isNull);

    // Now complete the mutation.
    releasePatch.complete();
    await patchFuture;
    await h.controller.refresh();
    // Completed item must not be restored.
    expect(items(h.native.current!).any((i) => i['kind'] == 'agenda'), isFalse);
  });

  test('failed scheduling mutation leaves alarms canceled until next successful sync', () async {
    final h = ReminderServer();
    addTearDown(h.controller.dispose);
    await h.start();
    expect(h.native.current, isNotNull);

    h.offline = true;
    try {
      await h.api.request(
        'PATCH',
        'agenda/items/activity',
        body: {'is_completed': true},
      );
    } catch (_) {}

    // Failure must leave native schedule canceled.
    expect(h.native.current, isNull);
  });

  test(
    'completion cancels before PATCH and reconciles without the old alarm',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      expect(
        items(h.native.current!).any((i) => i['kind'] == 'agenda'),
        isTrue,
      );
      await h.api.request(
        'PATCH',
        'agenda/items/activity',
        body: {'is_completed': true},
      );
      await h.controller.refresh();
      expect(
        items(h.native.current!).any((i) => i['kind'] == 'agenda'),
        isFalse,
      );
      expect(
        h.requests.where((r) => r.method != 'GET').map((r) => r.url.path),
        ['/api/v1/sessions/anonymous', '/api/v1/agenda/items/activity'],
      );
    },
  );

  test('denied permission and offline confirmation cancel rather than invent delivery', () async {
    final h = ReminderServer();
    addTearDown(h.controller.dispose);
    await h.start();
    h.native.permission = 'denied';
    await h.controller.refresh();
    expect(h.native.current, isNull);
    h.native.permission = 'granted';
    await h.controller.refresh();
    expect(h.native.current, isNotNull);
    h.offline = true;
    await h.controller.refresh();
    expect(h.native.current, isNull);
    expect(h.controller.error, isNotNull);
  });

  test(
    'in-flight response cannot restore alarms after session invalidation',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      final entered = Completer<void>(), release = Completer<void>();
      h.beforeInterventions = () async {
        entered.complete();
        await release.future;
      };
      final request = h.controller.refresh();
      await entered.future;
      h.api.sessions.invalidate();
      release.complete();
      await request;
      await Future<void>.delayed(Duration.zero);
      expect(h.native.current, isNull);
    },
  );

  test(
    'revocation cancels locally even when the server is unreachable',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      h.offline = true;
      await expectLater(h.api.sessions.revoke(), throwsA(isA<ApiException>()));
      expect(h.native.current, isNull);
      await expectLater(
        h.api.sessions.localProfileId(),
        throwsA(isA<SessionRecoveryException>()),
      );
    },
  );

  test(
    'consent revocation and profile deletion cancel before their HTTP request',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      await h.api.request(
        'POST',
        'privacy/consent-events',
        body: {'action': 'revoked'},
      );
      await h.controller.refresh();
      expect(
        items(h.native.current!).where((i) => i['kind'] == 'intervention'),
        isEmpty,
      );
      await h.api.request('DELETE', 'profiles/me');
      expect(h.native.current, isNull);
      await h.api.sessions.forgetDeletedProfile();
      await Future<void>.delayed(Duration.zero);
      expect(h.native.current, isNull);
    },
  );

  test('focus deadline follows pause/resume, rest and finish without pending writes', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(focus: 10, rest: 5));
    final first = h.sessions.reminder!;
    expect(
      first['at_ms'],
      server.time.add(const Duration(minutes: 10)).millisecondsSinceEpoch,
    );
    server.time = server.time.add(const Duration(minutes: 2));
    await h.sessions.event('pause');
    expect(h.sessions.reminder, isNull);
    server.time = server.time.add(const Duration(minutes: 3));
    await h.sessions.event('resume');
    expect(h.sessions.reminder!['key'], first['key']);
    expect(
      h.sessions.reminder!['at_ms'],
      (first['at_ms'] as int) + const Duration(minutes: 3).inMilliseconds,
    );
    server.time = server.time.add(const Duration(minutes: 8));
    await h.sessions.settleDeadline();
    expect(h.sessions.reminder!['kind'], 'rest');
    await h.sessions.finish();
    expect(h.sessions.reminder, isNull);
    final offline = FocusHarness(FocusServer()..loseResponse = 'start');
    await offline.sessions.start(focusPlan());
    expect(offline.sessions.pending, isTrue);
    expect(offline.sessions.reminder, isNull);
  });

  testWidgets(
    'API preparation has no simulated No molestar switch and retains contextual support at 320px',
    (tester) async {
      final h = ReminderServer();
      final repo = PendingPreparationRepository();
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraPrepareFocusPage(
            repository: repo,
            sessions: h.controller.focus,
            selectedActivity: null,
            eligibleActivities: const [],
          ),
        ),
      );
      repo.complete(0, 'Apoyo P-14');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('prepare_notifications_toggle')),
        findsNothing,
      );
      expect(
        find.textContaining('No molestar se configura desde Android'),
        findsNothing,
      );
      expect(find.text('Apoyo P-14'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('server and profile choices stay isolated and survive controller recreation', () async {
    final a = ReminderServer(),
        b = ReminderServer(base: 'http://other/api/v1'),
        c = ReminderServer(profile: 'other');
    for (final h in [a, b, c]) {
      addTearDown(h.controller.dispose);
      await h.start();
    }
    await a.controller.saveChoices({
      ...reminderDefaults,
      'agenda': false,
      'lead_minutes': 30,
    });
    await b.controller.refresh();
    await c.controller.refresh();
    await a.controller.refresh();
    expect(a.controller.choices['agenda'], isFalse);
    expect(b.controller.choices['agenda'], isTrue);
    expect(c.controller.choices['agenda'], isTrue);
    final restarted = ReminderServer();
    addTearDown(restarted.controller.dispose);
    await restarted.start();
    expect(restarted.controller.choices['lead_minutes'], 30);
    expect(restarted.native.current!['owner'], '${a.base}#profile');
  });

  testWidgets(
    'real reminder controls fit at 320px and dispose stops lifecycle polling',
    (tester) async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReminderControls(controller: h.controller, enabled: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ExpansionTile).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reminder-permission')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.controller.detach();
      final before = h.requests.length;
      h.controller.lifecycle(true);
      await tester.pump(const Duration(minutes: 2));
      expect(h.requests.length, before);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'an unrelated usage upload cannot release an in-flight agenda write',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      final api = h.api;
      final controller = h.controller;
      final entered = Completer<void>(), release = Completer<void>();
      h.beforePatch = () async {
        entered.complete();
        await release.future;
      };
      final pending = api.request(
        'PATCH',
        'agenda/items/activity',
        body: {'is_completed': true},
      );
      await entered.future;
      await api.request('POST', 'usage-metrics', body: {});
      await controller.refresh();
      final restoredDuringMutation = h.native.current != null;
      release.complete();
      await pending;
      expect(
        restoredDuringMutation,
        isFalse,
        reason: 'A usage upload did not start the agenda mutation',
      );
    },
  );

  test(
    'new session can schedule reminders after previous session revocation',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      await h.api.sessions.revoke();
      await h.api.sessions.startNew();
      await h.api.sessions.connect();
      await h.controller.refresh();
      expect(
        h.native.current,
        isNotNull,
        reason: 'Revocation completed and no mutation remains',
      );
    },
  );

  test('restarting Flutter preserves a previously authorized delayed agenda occurrence', () async {
    final h = ReminderServer();
    await h.start();
    expect(items(h.native.current!).any((i) => i['kind'] == 'agenda'), isTrue);
    h.controller.dispose();
    final reopened = LocalReminders(
      h.api,
      h.controller.focus,
      platform: h.native,
      now: () => instant.add(const Duration(minutes: 55)),
    );
    addTearDown(reopened.dispose);
    reopened.attach();
    await reopened.refresh();
    expect(
      items(h.native.current!).any((i) => i['kind'] == 'agenda'),
      isTrue,
      reason: 'The 12:50 occurrence was confirmed before restart and is only 5 minutes late',
    );
  });
  test(
    'consent revocation cancels before a stalled preflight and blocks refresh',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      expect(h.native.current, isNotNull);
      final entered = Completer<void>(), release = Completer<void>();
      h.beforeConsents = () async {
        expect(
          h.native.current,
          isNull,
          reason: 'Cancel before revocation reconciliation GET',
        );
        entered.complete();
        await release.future;
        throw http.ClientException('preflight lost network');
      };
      final operation = ApiSettings(h.api).setConsent(
        'usage_metrics_processing',
        false,
        noticeVersion: 'usage-v1',
      );
      final failed = expectLater(operation, throwsA(isA<ApiException>()));
      await entered.future;
      // Another GET can return the still-active remote consent while revocation waits.
      h.beforeConsents = null;
      await h.controller.refresh();
      expect(h.native.current, isNull);
      release.complete();
      await failed;
      expect(h.native.current, isNull);
      expect(
        h.requests.where((r) => r.url.path.endsWith('/consent-events')),
        isEmpty,
      );
      // Failure releases the operation's counter; a later explicit successful sync works.
      await h.controller.refresh();
      expect(h.native.current, isNotNull);
    },
  );

  test(
    'consent revocation balances both guards after a failed final POST',
    () async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      h.beforeConsentWrite = () async {
        throw http.ClientException('POST offline');
      };
      await expectLater(
        ApiSettings(h.api).setConsent(
          'usage_metrics_processing',
          false,
          noticeVersion: 'usage-v1',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(h.native.current, isNull);
      h.beforeConsentWrite = null;
      await h.controller.refresh();
      expect(
        h.native.current,
        isNotNull,
        reason: 'Neither outer preflight nor inner POST leaks a guard',
      );
      await ApiSettings(h.api).setConsent(
        'usage_metrics_processing',
        false,
        noticeVersion: 'usage-v1',
      );
      await h.controller.refresh();
      expect(
        items(h.native.current!).any((i) => i['kind'] == 'intervention'),
        isFalse,
      );
    },
  );

  test('unchanged expired focus and rest deadlines obey prior authorization and grace', () async {
    final server = FocusServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan(focus: 10, rest: 5));
    for (final kind in ['focus', 'rest']) {
      final first = h.sessions.reminder!;
      expect(first['kind'], kind);
      final due = DateTime.fromMillisecondsSinceEpoch(
        first['at_ms'] as int,
        isUtc: true,
      );
      server.time = due.add(const Duration(minutes: 3));
      final descriptor = h.sessions.reminder;
      expect(descriptor, first, reason: 'Confirmed phase has not transitioned');
      Json planned(Map<String, int> authorized) => reminderPlan(
        owner: 'http://focus/api/v1#profile',
        now: server.time,
        preferences: preferences(),
        choices: reminderDefaults,
        days: [],
        interventions: [],
        consents: [processing()],
        focus: descriptor,
        authorized: authorized,
      );
      final authorization = {first['key'] as String: first['at_ms'] as int};
      expect(items(planned(authorization)), [first]);
      expect(
        items(planned({})),
        isEmpty,
        reason: 'Never backfill an unscheduled expired alarm',
      );
      server.time = due.add(reminderGrace);
      expect(items(planned(authorization)), isEmpty);
      if (kind == 'focus') {
        server.time = due;
        await h.sessions.settleDeadline();
      }
    }
    await h.sessions.finish();
    expect(h.sessions.reminder, isNull);
  });
  testWidgets(
    'legacy intervention channel offers settings without changing user choices',
    (tester) async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReminderControls(controller: h.controller, enabled: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ExpansionTile).first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'habilita las notificaciones y los avisos emergentes',
        ),
        findsOneWidget,
      );
      final before = Map<String, dynamic>.from(h.controller.choices);
      await tester.ensureVisible(
        find.byKey(const Key('intervention-heads-up-settings')),
      );
      await tester.tap(find.byKey(const Key('intervention-heads-up-settings')));
      await tester.pumpAndSettle();
      expect(h.native.calls.last, 'openInterventionSettings');
      expect(h.controller.choices, before);
      expect(
        h.requests.where(
          (r) =>
              r.method != 'GET' && !r.url.path.endsWith('/sessions/anonymous'),
        ),
        isEmpty,
      );
      h.native.headsUp = true;
      await h.controller.refresh();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('El canal permite avisos emergentes'),
        findsOneWidget,
      );
      h.native.permission = 'denied';
      await h.controller.refresh();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('El canal permite avisos emergentes'),
        findsNothing,
      );
      expect(h.native.current, isNull);
      expect(tester.takeException(), isNull);
      h.controller.detach();
    },
  );
}
