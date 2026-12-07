import 'dart:async';
import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/usage/usage_metric_uploader.dart';
import 'package:eunora/core/usage/usage_capture_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_focus_sessions_test.dart'
    show FocusHarness, FocusServer, focusPlan, sessionId;
import 'usage_capture_test.dart' show UsagePlatform;

class MetricServer extends FocusServer {
  final bodies = <String>[];
  final stored = <String, Json>{};
  int? status;
  String? retryAfter;
  bool loseAck = false;
  bool wrongAck = false;
  Future<void> Function()? beforePost;
  @override
  Future<http.Response> send(http.Request request) async {
    if (!request.url.path.endsWith('/usage-metrics')) {
      return super.send(request);
    }
    await beforePost?.call();
    bodies.add(request.body);
    if (status != null) {
      return http.Response(
        '{}',
        status!,
        headers: {'retry-after': ?retryAfter},
      );
    }
    final body = jsonDecode(request.body) as Json;
    final id = body['client_metric_id'] as String;
    final previous = stored[id];
    if (previous != null) expect(body, previous);
    stored[id] = body;
    if (loseAck) {
      loseAck = false;
      throw http.ClientException('lost acknowledgement');
    }
    return response({
      'metric': {
        ...body,
        if (body['capture_context'] == 'general_usage_v1')
          'context_type': 'general_usage_v1',
        if (wrongAck)
          'window_end': time.add(const Duration(seconds: 1)).toIso8601String(),
      },
      'replayed': previous != null,
    }, previous == null ? 201 : 200);
  }
}

class MetricSettings extends ApiSettings {
  MetricSettings(super.api, this.grant);
  DateTime grant;
  bool active = true;
  bool current = true;
  bool general = false;
  bool generalEnabled = false;
  @override
  Future<bool> generalUsageAvailable() async => generalEnabled;
  Completer<void>? gate;
  @override
  Future<List<Json>> consents({String? expectedProfileId}) async {
    await gate?.future;
    return [
      {
        'consent_type': 'usage_metrics_processing',
        'is_active': active,
        'is_current': current,
        if (general) 'notice_version': ApiSettings.generalUsageNoticeVersion,
        if (general) 'last_action': 'granted',
        'occurred_at': grant.toIso8601String(),
      },
      {'consent_type': 'model_training', 'is_active': true},
    ];
  }
}

class MetricPlatform extends UsagePlatform {
  List<Json> windows = [];
  @override
  Future<Json> invoke(String method, [Json? arguments]) async => {
    ...await super.invoke(method, arguments),
    'windows': windows,
  };
}

Json window(
  DateTime start, {
  int minutes = 1,
  String category = 'social',
  String? focus = sessionId,
  bool known = true,
  int missing = 0,
  int idle = 0,
  int excluded = 0,
}) => {
  'id': newClientId(), 'window_start_ms': start.millisecondsSinceEpoch,
  'window_end_ms': start.add(Duration(minutes: minutes)).millisecondsSinceEpoch,
  'focus_session_id': focus, 'context_known': known,
  'category_taxonomy_version': 'categories-provisional-v1',
  'mapping_version': 'android-app-categories-v1',
  'categories': [
    {
      'category': category,
      'duration_ms': minutes * 60000 - missing - idle - excluded,
      'opening_count': 1,
    },
  ],
  'unobserved_ms': missing, 'idle_ms': idle, 'excluded_ms': excluded,
  // Native metadata must never be copied into an HTTP body.
  'package_name': 'private.package', 'event': 'private raw event',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<
    (
      FocusHarness,
      MetricServer,
      MetricSettings,
      MetricPlatform,
      UsageMetricUploader,
    )
  >
  setup() async {
    final server = MetricServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    final settings = MetricSettings(
      h.api,
      server.time.subtract(const Duration(minutes: 1)),
    );
    final platform = MetricPlatform();
    final start = server.time;
    platform.windows = [
      for (var i = 0; i < 5; i++) window(start.add(Duration(minutes: i))),
    ];
    server.time = start.add(const Duration(minutes: 5));
    final upload = UsageMetricUploader(
      settings: settings,
      focus: h.sessions,
      platform: platform,
      now: () => server.time,
    );
    addTearDown(upload.dispose);
    return (h, server, settings, platform, upload);
  }

  test('general aggregates are never uploaded with historical consent or disabled capability', () async {
    final server = MetricServer();
    final h = FocusHarness(server);
    await h.api.sessions.connect();
    final settings = MetricSettings(
      h.api,
      server.time.subtract(const Duration(minutes: 2)),
    );
    final native = MetricPlatform();
    final upload = UsageMetricUploader(
      settings: settings,
      focus: h.sessions,
      platform: native,
      now: () => server.time,
    );
    addTearDown(upload.dispose);
    Json generalWindow() => {
      ...window(server.time.subtract(const Duration(minutes: 1)), focus: null),
      'capture_context': 'general_usage_v1',
    };
    native.windows = [generalWindow()];
    await upload.refresh();
    expect(server.bodies, isEmpty);
    settings.general = true;
    await upload.refresh();
    expect(server.bodies, isEmpty);
    settings.generalEnabled = true;
    server.time = server.time.add(const Duration(minutes: 2));
    native.windows = [generalWindow()];
    await upload.refresh();
    final body = jsonDecode(server.bodies.single) as Json;
    expect(body['capture_context'], 'general_usage_v1');
    expect(body['focus_session_id'], isNull);
    expect(body.containsKey('package_name'), isFalse);
    expect(upload.snapshot['confirmed'], 1);
  });

  test('ANA02 waits for an eligible metric acknowledgement before reading analytics', () async {
    final server = MetricServer();
    final h = FocusHarness(server);
    await h.sessions.start(focusPlan());
    final settings = MetricSettings(
      h.api,
      server.time.subtract(const Duration(minutes: 1)),
    );
    final platform = MetricPlatform();
    final start = server.time;
    platform.windows = [
      for (var i = 0; i < 5; i++) window(start.add(Duration(minutes: i))),
    ];
    server.time = start.add(const Duration(minutes: 5));
    final upload = UsageMetricUploader(
      settings: settings,
      focus: h.sessions,
      platform: platform,
      now: () => server.time,
    );
    final controller = UsageCaptureController(
      settings: settings,
      focus: h.sessions,
      platform: platform,
      uploader: upload,
      now: () => server.time,
    );
    addTearDown(controller.dispose);
    final entered = Completer<void>();
    final release = Completer<void>();
    server.beforePost = () async {
      if (!entered.isCompleted) entered.complete();
      await release.future;
    };
    var refreshed = false;
    final refresh = controller.refreshForAnalytics().then(
      (_) => refreshed = true,
    );
    try {
      await entered.future.timeout(const Duration(seconds: 3));
      expect(refreshed, isFalse);
      expect(upload.snapshot['state'], 'sending');
    } finally {
      release.complete();
    }
    await refresh;
    expect(refreshed, isTrue);
    expect(upload.snapshot['confirmed'], 1);
    expect(server.bodies, hasLength(1));
    // Repeated user refresh must not bypass rate limits or duplicate a body.
    await controller.refreshForAnalytics();
    expect(server.bodies, hasLength(1));
  });

  test(
    'ANA02 distinguishes a short buffered observation from no data',
    () async {
      final (h, server, _, platform, upload) = await setup();
      platform.windows = [
        window(server.time.subtract(const Duration(minutes: 1))),
      ];
      await upload.refresh();
      expect(upload.snapshot['pending'], 0);
      expect(upload.snapshot['buffered_windows'], 1);
      expect(server.bodies, isEmpty);
      await h.sessions.event('pause');
      await upload.refresh();
      expect(upload.snapshot['buffered_windows'], 0);
      expect(upload.snapshot['confirmed'], 1);
      expect(
        (jsonDecode(server.bodies.single) as Json)['observed_duration_seconds'],
        60,
      );
    },
  );

  test('mixed categories are queued after five observed minutes', () async {
    final (_, server, _, platform, upload) = await setup();
    final start = server.time.subtract(const Duration(minutes: 5));
    platform.windows = [
      window(start),
      window(start.add(const Duration(minutes: 1))),
      window(start.add(const Duration(minutes: 2)), category: 'video'),
      window(start.add(const Duration(minutes: 3)), category: 'communication'),
      window(start.add(const Duration(minutes: 4))),
    ];
    platform.windows.last['categories'] = [
      {'category': 'video', 'duration_ms': 30000, 'opening_count': 1},
      {'category': 'communication', 'duration_ms': 30000, 'opening_count': 1},
    ];
    await upload.refresh();
    expect(server.bodies, hasLength(1));
    expect(upload.snapshot['pending'], 2);
    for (var i = 0; i < 2; i++) {
      server.time = server.time.add(UsageMetricUploader.spacing);
      await upload.refresh();
    }
    final bodies = server.bodies.map((raw) => jsonDecode(raw) as Json).toList();
    expect(
      {
        for (final b in bodies)
          b['observed_category']: b['observed_duration_seconds'],
      },
      {'social': 120, 'video': 90, 'communication': 90},
    );
    expect(bodies.map((b) => b['window_start']).toSet(), hasLength(1));
    expect(bodies.map((b) => b['window_end']).toSet(), hasLength(1));
    expect(bodies.every((b) => b['coverage_complete'] == true), isTrue);
    expect(upload.snapshot['pending'], 0);
    await upload.refresh();
    expect(server.bodies, hasLength(3));
  });

  test('continuous deviation survives a subsecond start and reaches 300 real seconds', () async {
    final (_, server, _, platform, upload) = await setup();
    final first = platform.windows.first;
    first['categories'][0]['duration_ms'] = 59999;
    first['excluded_ms'] = 1;
    await upload.refresh();
    expect(server.bodies, isEmpty, reason: '299999ms is not 300 seconds');
    platform.windows.add(window(server.time));
    server.time = server.time.add(const Duration(minutes: 1));
    await upload.refresh();
    final body = jsonDecode(server.bodies.single) as Json;
    expect(body['observed_duration_seconds'], 359);
    expect(body['coverage_complete'], isTrue);
    expect(body['focus_session_id'], sessionId);
    expect(upload.snapshot['confirmed'], 1);
    await upload.refresh();
    expect(server.bodies, hasLength(1));
  });

  test(
    'partial coverage does not poison the following five complete minutes',
    () async {
      final (_, server, _, platform, upload) = await setup();
      final start = server.time.subtract(const Duration(minutes: 5));
      platform.windows = [
        window(start, missing: 1000),
        for (var i = 1; i <= 5; i++) window(start.add(Duration(minutes: i))),
      ];
      server.time = start.add(const Duration(minutes: 6));
      await upload.refresh();
      expect(
        (jsonDecode(server.bodies.first) as Json)['coverage_complete'],
        isFalse,
      );
      server.time = server.time.add(UsageMetricUploader.spacing);
      await upload.refresh();
      final complete = jsonDecode(server.bodies.last) as Json;
      expect(complete['observed_duration_seconds'], 300);
      expect(complete['coverage_complete'], isTrue);
      expect(server.bodies, hasLength(2));
    },
  );

  test('groups disjoint native minutes, persists UUID before POST and sends only aggregates', () async {
    final (_, server, _, platform, upload) = await setup();
    platform.diagnostics = {
      'last_read_success_ms': server.time.millisecondsSinceEpoch,
      'last_read_event_count': 8,
      'reconstruction_state': 'observed',
      'active_candidate_count': 1,
      'late_closures_recovered': 2,
      'lease_confirmed_at_ms': server.time.millisecondsSinceEpoch,
      'lease_valid': true,
      'lease_remaining_ms': 110000,
    };
    final prefs = await SharedPreferences.getInstance();
    server.beforePost = () async {
      final key = prefs.getKeys().singleWhere(
        (k) => k.startsWith('eunora.usage-outbox.'),
      );
      final journal = jsonDecode(prefs.getString(key)!) as Json;
      expect(journal['pending'], hasLength(1));
    };
    await upload.refresh();
    expect(server.bodies, hasLength(1));
    final body = jsonDecode(server.bodies.single) as Json;
    expect(body['observed_duration_seconds'], 300);
    expect(body['opening_count'], 5);
    expect(body['coverage_complete'], isTrue);
    expect(body['focus_session_id'], sessionId);
    expect(
      body.keys,
      unorderedEquals([
        'client_metric_id',
        'focus_session_id',
        'observed_category',
        'category_taxonomy_version',
        'window_start',
        'window_end',
        'observed_duration_seconds',
        'opening_count',
        'coverage_complete',
      ]),
    );
    expect(upload.snapshot['confirmed'], 1);
    await upload.refresh();
    expect(server.bodies, hasLength(1));
    expect(platform.windows, hasLength(5));
  });

  test('lost acknowledgement and process restart replay identical UUID and body once', () async {
    final (h, server, settings, platform, upload) = await setup();
    server.loseAck = true;
    await upload.refresh();
    expect(upload.snapshot['pending'], 1);
    expect(upload.snapshot['confirmed'], 0);
    final restarted = UsageMetricUploader(
      settings: settings,
      focus: h.sessions,
      platform: platform,
      now: () => server.time,
    );
    addTearDown(restarted.dispose);
    await restarted.refresh();
    expect(server.bodies, hasLength(1));
    server.time = server.time.add(const Duration(minutes: 1));
    await restarted.refresh();
    expect(server.bodies, hasLength(2));
    expect(server.bodies[0], server.bodies[1]);
    expect(server.stored, hasLength(1));
    expect(restarted.snapshot['confirmed'], 1);
  });

  for (final status in [429, 500, 409, 422]) {
    test(
      'status $status retains exact body and respects backoff or explicit conflict retry',
      () async {
        final (_, server, _, _, upload) = await setup();
        server.status = status;
        server.retryAfter = '120';
        await upload.refresh();
        expect(upload.snapshot['pending'], 1);
        expect(upload.snapshot['confirmed'], 0);
        server.status = null;
        await upload.refresh();
        expect(server.bodies, hasLength(1));
        server.time = server.time.add(const Duration(minutes: 3));
        if (status == 409 || status == 422) {
          await upload.refresh();
          expect(server.bodies, hasLength(1));
          await upload.retry();
        } else {
          await upload.refresh();
        }
        expect(server.bodies, hasLength(2));
        expect(server.bodies[1], server.bodies[0]);
        expect(upload.snapshot['pending'], 0);
      },
    );
  }

  test('quota spacing applies to different categories and windows after restart', () async {
    final (h, server, settings, platform, upload) = await setup();
    platform.windows[1]['categories'][0]['category'] = 'video';
    platform.windows.add(window(server.time));
    server.time = server.time.add(const Duration(minutes: 1));
    await upload.refresh();
    expect(upload.snapshot['pending'], 1);
    final restarted = UsageMetricUploader(
      settings: settings,
      focus: h.sessions,
      platform: platform,
      now: () => server.time,
    );
    addTearDown(restarted.dispose);
    await restarted.refresh();
    expect(server.bodies, hasLength(1));
    server.time = server.time.add(UsageMetricUploader.spacing);
    await restarted.refresh();
    expect(server.bodies, hasLength(2));
    final a = jsonDecode(server.bodies[0]) as Json;
    final b = jsonDecode(server.bodies[1]) as Json;
    expect(a['window_start'], b['window_start']);
    expect(a['window_end'], b['window_end']);
    expect(
      a['observed_duration_seconds'] + b['observed_duration_seconds'],
      300,
    );
    expect(
      {
        a['observed_category']: a['observed_duration_seconds'],
        b['observed_category']: b['observed_duration_seconds'],
      },
      {'social': 240, 'video': 60},
    );
    expect(
      a['window_end'],
      DateTime.fromMillisecondsSinceEpoch(
        platform.windows[4]['window_end_ms'] as int,
        isUtc: true,
      ).toIso8601String(),
    );
    // The sixth minute is not lost: it remains ungrouped while focus is active.
    await restarted.refresh();
    expect(server.bodies, hasLength(2));
    await h.sessions.event('pause');
    server.time = server.time.add(UsageMetricUploader.spacing);
    await restarted.refresh();
    expect(server.bodies, hasLength(3));
    final tail = jsonDecode(server.bodies.last) as Json;
    expect(tail['window_start'], a['window_end']);
    expect(tail['observed_duration_seconds'], 60);
    expect(tail['observed_category'], 'social');
    expect(tail['client_metric_id'], isNot(a['client_metric_id']));
    expect(tail['client_metric_id'], isNot(b['client_metric_id']));
    expect(restarted.snapshot['pending'], 0);
    await restarted.refresh();
    expect(server.bodies, hasLength(3));
  });

  test('permission, manual pause, pending focus and outdated consent block sending', () async {
    final (h, server, settings, platform, upload) = await setup();
    platform.permission = 'denied';
    await upload.refresh();
    expect(upload.snapshot['state'], 'permission_required');
    platform.permission = 'granted';
    platform.paused = true;
    await upload.refresh();
    expect(upload.snapshot['state'], 'paused');
    platform.paused = false;
    h.sessions.blocked = true;
    await upload.refresh();
    expect(upload.snapshot['state'], 'focus_pending');
    h.sessions.blocked = false;
    settings.current = false;
    await upload.refresh();
    expect(upload.snapshot['state'], 'consent_required');
    expect(server.bodies, isEmpty);
  });

  test('revocation clears unsent data and a later grant does not revive older windows', () async {
    final (_, server, settings, _, upload) = await setup();
    server.status = 500;
    await upload.refresh();
    expect(upload.snapshot['pending'], 1);
    settings.active = false;
    await upload.refresh();
    expect(upload.snapshot['pending'], 0);
    settings.active = true;
    settings.grant = server.time;
    server.time = server.time.add(const Duration(minutes: 2));
    server.status = null;
    await upload.refresh();
    expect(server.bodies, hasLength(1));
  });

  test(
    'offline revocation followed by new grant also removes old pending bodies',
    () async {
      final (_, server, settings, _, upload) = await setup();
      server.status = 500;
      await upload.refresh();
      settings.grant = server.time;
      server.time = server.time.add(const Duration(minutes: 2));
      server.status = null;
      await upload.refresh();
      expect(upload.snapshot['pending'], 0);
      expect(server.bodies, hasLength(1));
    },
  );

  test('profile invalidation during consent read prevents POST', () async {
    final (_, server, settings, _, upload) = await setup();
    settings.gate = Completer<void>();
    final running = upload.refresh();
    await Future<void>.delayed(Duration.zero);
    upload.invalidate();
    settings.gate!.complete();
    await running;
    expect(server.bodies, isEmpty);
  });

  test('401 preserves queue and credential and never creates a replacement profile', () async {
    final (h, server, _, _, upload) = await setup();
    final credential = h.credentials.value;
    server.status = 401;
    await upload.refresh();
    expect(upload.snapshot['state'], 'session_required');
    expect(upload.snapshot['pending'], 1);
    expect(h.credentials.value, credential);
    await upload.refresh();
    expect(server.bodies, hasLength(1));
  });

  test(
    'partial coverage stays explicit; unknown category is still an observation',
    () async {
      final (_, server, _, platform, upload) = await setup();
      platform.windows = [
        window(
          server.time.subtract(const Duration(minutes: 5)),
          minutes: 5,
          category: 'unknown',
          missing: 10000,
        ),
      ];
      await upload.refresh();
      final body = jsonDecode(server.bodies.single) as Json;
      expect(body['coverage_complete'], isFalse);
      expect(body['observed_category'], 'unknown');
      expect(body['observed_duration_seconds'], 290);
    },
  );

  test('no fabricated zero metrics for idle or excluded time; partial tail waits until focus stops', () async {
    final (h, server, _, platform, upload) = await setup();
    platform.windows = [
      window(server.time.subtract(const Duration(minutes: 1)), idle: 60000),
    ];
    platform.windows.single['categories'] = [];
    await upload.refresh();
    expect(server.bodies, isEmpty);
    await h.sessions.event('pause');
    await upload.refresh();
    expect(server.bodies, isEmpty);
    platform.windows = [
      window(server.time.subtract(const Duration(minutes: 1))),
    ];
    await upload.refresh();
    expect(server.bodies, hasLength(1));
    expect(
      (jsonDecode(server.bodies.single) as Json)['observed_duration_seconds'],
      60,
    );
  });

  test(
    'work boundaries and context changes cannot join separate episodes',
    () async {
      final (h, server, _, platform, upload) = await setup();
      final start = server.time.subtract(const Duration(minutes: 5));
      server.time = start.add(const Duration(minutes: 2));
      await h.sessions.event('pause');
      await h.sessions.event('resume');
      server.time = start.add(const Duration(minutes: 5));
      platform.windows[4]['context_known'] = false;
      platform.windows[4]['focus_session_id'] = null;
      await upload.refresh();
      expect(
        (jsonDecode(server.bodies.single) as Json)['observed_duration_seconds'],
        120,
      );
      server.time = server.time.add(UsageMetricUploader.spacing);
      await upload.refresh();
      expect(
        (jsonDecode(server.bodies[1]) as Json)['observed_duration_seconds'],
        120,
      );
      server.time = server.time.add(UsageMetricUploader.spacing);
      await upload.refresh();
      expect(
        (jsonDecode(server.bodies[2]) as Json)['focus_session_id'],
        isNull,
      );
    },
  );

  test('overlapping or invalid native windows stop sending without accepting zero coverage', () async {
    final (_, server, _, platform, upload) = await setup();
    platform.windows.add(
      window(server.time.subtract(const Duration(minutes: 2)), minutes: 2),
    );
    await upload.refresh();
    expect(upload.snapshot['state'], 'invalid_data');
    expect(server.bodies, isEmpty);
  });

  test(
    'wrong interval acknowledgement preserves the immutable pending metric',
    () async {
      final (_, server, _, _, upload) = await setup();
      server.wrongAck = true;
      await upload.refresh();
      expect(upload.snapshot['pending'], 1);
      expect(upload.snapshot['confirmed'], 0);
    },
  );

  test('24 hour expiry is visible and never posts stale operations', () async {
    final (_, server, _, _, upload) = await setup();
    server.status = 500;
    await upload.refresh();
    server.time = server.time.add(const Duration(hours: 25));
    server.status = null;
    await upload.refresh();
    expect(upload.snapshot['expired'], 1);
    expect(upload.snapshot['pending'], 0);
    expect(server.bodies, hasLength(1));
  });

  test(
    'corrupt journal is retained and cannot send the previous in-memory queue',
    () async {
      final (_, server, _, _, upload) = await setup();
      server.status = 500;
      await upload.refresh();
      final prefs = await SharedPreferences.getInstance();
      final key = prefs.getKeys().singleWhere(
        (k) => k.startsWith('eunora.usage-outbox.'),
      );
      await prefs.setString(key, '{broken');
      server.status = null;
      server.time = server.time.add(const Duration(minutes: 2));
      await upload.refresh();
      expect(upload.snapshot['state'], 'invalid_data');
      expect(prefs.getString(key), '{broken');
      expect(server.bodies, hasLength(1));
    },
  );

  test('profile switch partitions pending metrics and cannot upload previous owner data', () async {
    final (_, server, _, platform, upload) = await setup();
    server.status = 500;
    await upload.refresh();
    final otherServer = MetricServer()..profile = 'other-profile';
    final other = FocusHarness(otherServer);
    await other.sessions.start(focusPlan());
    otherServer.time = server.time;
    final settings = MetricSettings(
      other.api,
      server.time.subtract(const Duration(minutes: 10)),
    );
    final differentPlatform = MetricPlatform();
    final different = UsageMetricUploader(
      settings: settings,
      focus: other.sessions,
      platform: differentPlatform,
      now: () => otherServer.time,
    );
    addTearDown(different.dispose);
    await different.refresh();
    expect(different.snapshot['pending'], 0);
    expect(otherServer.bodies, isEmpty);
    expect(platform.windows, isNotEmpty);
    final prefs = await SharedPreferences.getInstance();
    final oldKey = prefs.getKeys().singleWhere(
      (k) => k.startsWith('eunora.usage-outbox.') && k.endsWith('.profile'),
    );
    expect(
      (jsonDecode(prefs.getString(oldKey)!) as Json)['pending'],
      hasLength(1),
    );
  });
}
