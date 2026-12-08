import 'dart:async';
import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_interventions.dart';
import 'package:eunora/core/reminders/local_reminders.dart';
import 'package:eunora/core/usage/usage_metric_uploader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_focus_sessions_test.dart' show FocusHarness, focusPlan;
import 'local_reminders_p15_test.dart'
    show RecordingReminders, preferences, processing, items;
import 'usage_metric_uploader_test.dart'
    show MetricServer, MetricSettings, MetricPlatform, window;

// Wire fixture only: detection remains exclusively in the backend.
class _PipelineServer extends MetricServer {
  final reads = <String>[];
  bool agendaUnavailable = false;
  late final grant = time.subtract(const Duration(minutes: 1));
  Json get suggestion => {
    'id': '00000000-0000-4000-8000-000000000099',
    'message': 'Puedes volver a tu intención.',
    'explanation': 'Categoría distinta durante el foco.',
    'status': 'pending',
    'generated_at': time.toIso8601String(),
    'strategy_name': 'rules',
    'strategy_version': 'test-contract',
  };
  @override
  Future<http.Response> send(http.Request request) async {
    final path = request.url.path;
    reads.add('${request.method} $path');
    if (path.endsWith('/intervention-preferences')) {
      return response(preferences());
    }
    if (path.endsWith('/privacy/consents')) {
      return response([processing(at: grant)]);
    }
    if (path.endsWith('/agenda/range')) {
      if (agendaUnavailable) throw http.ClientException('agenda unavailable');
      return response({'days': []});
    }
    if (path.endsWith('/guiding-intentions/current')) {
      return response({
        'area': 'focus_study',
        'statement_kind': 'preset',
        'statement_key': 'eunora.focus_study.one_thing.v1',
      });
    }
    if (path.endsWith('/interventions')) {
      return response(stored.isEmpty ? [] : [suggestion]);
    }
    if (path.endsWith('/interventions/${suggestion['id']}')) {
      expect(request.url.queryParameters['delivery_channel'], 'android');
      expect(request.url.queryParameters['deliverable_only'], 'true');
      return response({
        ...suggestion,
        'delivery': {
          'contract_version': 'intervention-delivery-v1',
          'channel': 'android',
          'occurrence_key':
              'intervention:${suggestion['id']}:${time.millisecondsSinceEpoch}',
          'checked_at': time.toIso8601String(),
          'expires_at': time.add(const Duration(seconds: 60)).toIso8601String(),
        },
      });
    }
    return super.send(request);
  }
}

class _ObservedReminders extends RecordingReminders {
  final received = Completer<void>();
  @override
  Future<Json> invoke(String method, [Json? arguments]) async {
    final result = await super.invoke(method, arguments);
    if (method == 'replace' &&
        items(arguments!).any((i) => i['kind'] == 'intervention') &&
        !received.isCompleted) {
      received.complete();
    }
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('confirmed metric refreshes API interventions and authorizes delivery while Flutter is in background', () async {
    final server = _PipelineServer();
    final h = FocusHarness(server);
    final grant = server.grant;
    await h.sessions.start(focusPlan(withTask: true));
    final capture = MetricPlatform();
    final start = server.time;
    capture.windows = [
      for (var i = 0; i < 6; i++) window(start.add(Duration(minutes: i))),
    ];
    // Real aggregate partition: 1ms in Eunora, 359999ms in the observed category.
    capture.windows.first['excluded_ms'] = 1;
    capture.windows.first['categories'][0]['duration_ms'] = 59999;
    server.time = start.add(const Duration(minutes: 6));
    final uploader = UsageMetricUploader(
      settings: MetricSettings(h.api, grant),
      focus: h.sessions,
      platform: capture,
      now: () => server.time,
    );
    final native = _ObservedReminders();
    final reminders = LocalReminders(
      h.api,
      h.sessions,
      platform: native,
      now: () => server.time,
    );
    addTearDown(uploader.dispose);
    addTearDown(reminders.dispose);
    reminders.attach();
    reminders.lifecycle(false);
    await reminders.refresh();
    expect(
      items(native.current!).where((i) => i['kind'] == 'intervention'),
      isEmpty,
    );
    await uploader.refresh();
    expect(uploader.snapshot['confirmed'], 1);
    final posted = jsonDecode(server.bodies.single) as Json;
    expect(posted['observed_duration_seconds'], 359);
    expect(posted['coverage_complete'], isTrue);
    await native.received.future.timeout(const Duration(seconds: 3));
    final first = items(native.current!)
        .singleWhere((i) => i['kind'] == 'intervention');
    expect(first['at_ms'], server.time.millisecondsSinceEpoch);
    // Keep the original fail-closed schedule policy on agenda errors.
    // The previous occurrence must not be replaced by an incomplete schedule.
    server.agendaUnavailable = true;
    await reminders.refresh();
    expect(reminders.error, isNotNull);
    expect(native.current, isNull);
    server.agendaUnavailable = false;
    final visible = await ApiInterventions(h.api).list(deliverable: true);
    expect(visible.single.id, server.suggestion['id']);
    expect(visible.single.title, server.suggestion['message']);
    await reminders.refresh();
    expect(reminders.error, isNull);
    final repeated = items(native.current!)
        .singleWhere((i) => i['kind'] == 'intervention');
    expect(
      repeated,
      first,
      reason: 'The native ledger receives the same occurrence identity and due time',
    );
    expect(
      server.reads.where((p) => p == 'GET /api/v1/interventions').length,
      greaterThanOrEqualTo(2),
    );
    expect(server.bodies, hasLength(1));
  });
}
