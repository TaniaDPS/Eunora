import 'dart:async';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/usage/android_usage_capture.dart';
import 'package:eunora/core/usage/usage_capture_controller.dart';
import 'package:eunora/core/usage/usage_capture_widgets.dart';
import 'package:eunora/features/profile/pages/api_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_focus_sessions_test.dart'
    show FocusServer, FocusHarness, focusPlan, sessionId;
import 'api_settings_test.dart' show SettingsServer;

class UsagePlatform extends AndroidUsageCapture {
  Future<void> Function()? confirm;
  @override
  void onConfirmationNeeded(Future<void> Function()? callback) =>
      confirm = callback;
  String permission = 'granted';
  String? owner;
  bool paused = false;
  bool revocationGuard = false;
  int pauseVersion = 0;
  bool running = false;
  bool serviceAlive = false;
  bool failPause = false;
  String state = 'no_active_focus';
  final calls = <Json>[];
  Json? lastPolicy;
  Json diagnostics = {};
  @override
  Future<UsageJson> invoke(String method, [UsageJson? arguments]) async {
    calls.add({'method': method, ...?arguments});
    if (method == 'stop') {
      running = false;
      serviceAlive = false;
      state = 'checking';
    }
    if (method == 'waitForConsent') {
      running = false;
      state = 'confirmation_required';
    }
    if (method == 'pause') {
      if (failPause) throw StateError('native storage unavailable');
      final value = arguments!['paused'] as bool;
      if (value || arguments['expected_pause_version'] == pauseVersion) {
        paused = value;
        revocationGuard = value;
        pauseVersion++;
      }
      if (paused) {
        running = false;
        state = 'paused';
      }
    }
    if (method == 'configure') {
      lastPolicy = arguments;
      if (owner != arguments!['owner']) {
        owner = arguments['owner'] as String;
        paused = false;
        revocationGuard = false;
        pauseVersion = 0;
      }
      if (arguments['general_usage'] == true &&
          arguments['allowed'] == true &&
          permission == 'granted' &&
          paused &&
          !revocationGuard) {
        paused = false;
        pauseVersion++;
      }
      final ready =
          arguments['allowed'] == true &&
          (arguments['focus_id'] != null ||
              arguments['general_usage'] == true) &&
          permission == 'granted' &&
          !paused;
      running = ready && (serviceAlive || arguments['foreground'] == true);
      serviceAlive = running;
      state = paused
          ? 'paused'
          : arguments['allowed'] != true
          ? 'consent_required'
          : permission != 'granted'
          ? 'denied'
          : arguments['focus_id'] == null && arguments['general_usage'] != true
          ? 'no_active_focus'
          : running
          ? 'capturing'
          : 'waiting_foreground';
    }
    final policy = lastPolicy;
    final captureContext = !running
        ? null
        : (policy?['focus_id'] != null ? 'focus_work_v1' : 'general_usage_v1');
    return {
      'permission': permission,
      'state': state,
      'running': running,
      'capture_context': captureContext,
      'paused': paused,
      'pause_version': pauseVersion,
      'windows': [],
      ...diagnostics,
    };
  }
}

class CaptureSettings extends ApiSettings {
  CaptureSettings(super.api);
  bool granted = true;
  bool current = true;
  bool training = false;
  bool general = false;
  bool generalEnabled = false;
  @override
  Future<bool> generalUsageAvailable() async => generalEnabled;
  bool offline = false;
  Completer<List<Json>>? waitForConsent;
  @override
  Future<List<Json>> consents({String? expectedProfileId}) async {
    if (offline) throw const ApiException(null, 'offline');
    if (waitForConsent != null) return waitForConsent!.future;
    return [
      {
        'consent_type': 'usage_metrics_processing',
        'is_active': granted,
        'is_current': current,
        if (general) 'notice_version': ApiSettings.generalUsageNoticeVersion,
        if (general) 'last_action': 'granted',
        if (general) 'occurred_at': '2026-01-01T00:00:00Z',
      },
      {'consent_type': 'model_training', 'is_active': training},
    ];
  }
}

class DeferredFocusServer extends FocusServer {
  Completer<void>? readGate;

  @override
  Future<http.Response> send(http.Request request) async {
    if (request.method == 'GET' &&
        request.url.path.endsWith('/focus-sessions/$sessionId')) {
      await readGate?.future;
    }
    return super.send(request);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'daily capture needs both confirmed expanded consent and server flag',
    () async {
      final h = FocusHarness(FocusServer());
      await h.api.sessions.connect();
      final settings = CaptureSettings(h.api);
      final native = UsagePlatform();
      final capture = UsageCaptureController(
        settings: settings,
        focus: h.sessions,
        platform: native,
      );
      addTearDown(capture.dispose);
      await capture.refresh();
      expect(native.lastPolicy?['general_usage'], isNull);
      settings.generalEnabled = true;
      await capture.refresh();
      expect(native.lastPolicy?['general_usage'], isNull);
      settings.general = true;
      await capture.refresh();
      expect(native.lastPolicy?['general_usage'], isTrue);
      expect(native.running, isTrue);
      expect(native.lastPolicy?['focus_id'], isNull);
      settings.generalEnabled = false;
      await capture.refresh();
      expect(native.lastPolicy?['general_usage'], isNull);
      expect(native.running, isFalse);
    },
  );

  test('daily capture recovers a legacy pause without granting consent again', () async {
    final h = FocusHarness(FocusServer());
    await h.api.sessions.connect();
    final settings = CaptureSettings(h.api)
      ..general = true
      ..generalEnabled = true;
    final native = UsagePlatform();
    final capture = UsageCaptureController(
      settings: settings,
      focus: h.sessions,
      platform: native,
    );
    addTearDown(capture.dispose);
    await capture.refresh();
    native.paused = true;
    native.running = false;
    native.serviceAlive = false;
    await capture.refresh();
    expect(native.paused, isFalse);
    expect(native.running, isTrue);
    // A deliberate pause in the current build survives repeated confirmations.
    await capture.pause();
    await capture.refresh();
    await capture.refreshForAnalytics();
    expect(native.paused, isTrue);
    expect(native.running, isFalse);
    await capture.resume();
    expect(native.paused, isFalse);
    expect(native.running, isTrue);
    expect(settings.granted, isTrue);
  });

  test('native confirmation channel invokes and detaches the existing controller callback', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const platform = AndroidUsageCapture();
    var confirmations = 0;
    platform.onConfirmationNeeded(() async {
      confirmations++;
    });
    addTearDown(() {
      platform.onConfirmationNeeded(null);
      debugDefaultTargetPlatformOverride = null;
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final call = const StandardMethodCodec().encodeMethodCall(
      const MethodCall('confirmPolicy'),
    );
    await messenger.handlePlatformMessage(
      AndroidUsageCapture.channel.name,
      call,
      null,
    );
    expect(confirmations, 1);
    platform.onConfirmationNeeded(null);
    await messenger.handlePlatformMessage(
      AndroidUsageCapture.channel.name,
      call,
      null,
    );
    expect(confirmations, 1);
  });

  test('native background channel syncs only while the controller is attached and hidden', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final h = FocusHarness(FocusServer());
    await h.sessions.start(focusPlan());
    final platform = UsagePlatform();
    var synced = 0;
    final controller = UsageCaptureController(
      settings: CaptureSettings(h.api),
      focus: h.sessions,
      platform: platform,
      onBackgroundSync: () async {
        synced++;
      },
    );
    addTearDown(controller.dispose);
    controller.attach();
    await controller.refresh();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final call = const StandardMethodCodec().encodeMethodCall(
      const MethodCall('sync'),
    );
    Future<void> tick() => messenger.handlePlatformMessage(
      AndroidUsageCapture.backgroundChannel.name,
      call,
      null,
    );
    await tick();
    expect(synced, 0);
    controller.lifecycle(false);
    await tick();
    expect(synced, 1);
    controller.detach();
    await tick();
    expect(synced, 1);
  });

  Future<(FocusHarness, CaptureSettings, UsagePlatform, UsageCaptureController)>
  setup({bool start = true, FocusServer? server}) async {
    final h = FocusHarness(server ?? FocusServer());
    if (start) {
      await h.sessions.start(focusPlan());
    } else {
      await h.api.sessions.connect();
    }
    final settings = CaptureSettings(h.api);
    final platform = UsagePlatform();
    final controller = UsageCaptureController(
      settings: settings,
      focus: h.sessions,
      platform: platform,
      now: () => h.server.time,
    );
    addTearDown(controller.dispose);
    return (h, settings, platform, controller);
  }

  test(
    'capture uses a confirmed work session and the remaining block deadline',
    () async {
      final (h, _, platform, controller) = await setup();
      h.server.time = h.server.time.add(const Duration(minutes: 5));
      await controller.refresh();
      expect(platform.running, isTrue);
      expect(platform.lastPolicy!['focus_id'], sessionId);
      expect(platform.lastPolicy!['owner'], 'http://focus/api/v1#profile');
      expect(
        platform.lastPolicy!['work_end_ms'],
        h.server.time.add(const Duration(minutes: 25)).millisecondsSinceEpoch,
      );
      expect(platform.lastPolicy!.keys, isNot(contains('token')));
      expect(platform.lastPolicy!.keys, isNot(contains('package_name')));
    },
  );

  test('native background confirmation reuses one refresh and never authorizes stale consent', () async {
    final (h, settings, platform, controller) = await setup();
    controller.attach();
    await controller.refresh();
    controller.lifecycle(false);
    h.server.time = h.server.time.add(const Duration(minutes: 3));
    settings.waitForConsent = Completer<List<Json>>();
    final first = platform.confirm!();
    final duplicate = platform.confirm!();
    expect(identical(first, duplicate), isTrue);
    settings.waitForConsent!.complete([
      {
        'consent_type': 'usage_metrics_processing',
        'is_active': true,
        'is_current': true,
      },
    ]);
    await first;
    expect(platform.running, isTrue);
    expect(platform.lastPolicy!['foreground'], isFalse);
    settings.waitForConsent = null;
    settings.current = false;
    await platform.confirm!();
    expect(platform.running, isFalse);
    settings.current = true;
    settings.granted = false;
    await platform.confirm!();
    expect(platform.running, isFalse);
    controller.detach();
    expect(platform.confirm, isNull);
  });

  test('background confirmation fails closed offline and restarts only after a current grant', () async {
    final (h, settings, platform, controller) = await setup();
    controller.attach();
    await controller.refresh();
    controller.lifecycle(false);
    settings.offline = true;
    await platform.confirm!();
    expect(platform.running, isFalse);
    expect(platform.state, 'confirmation_required');
    settings.offline = false;
    await platform.confirm!();
    expect(platform.running, isTrue);
    platform.permission = 'denied';
    await platform.confirm!();
    expect(platform.running, isFalse);
    platform.permission = 'granted';
    h.server.time = h.server.time.add(const Duration(minutes: 31));
    await platform.confirm!();
    expect(platform.running, isFalse);
    expect(platform.lastPolicy!['focus_id'], isNull);
  });

  test(
    'training consent cannot enable capture without processing consent',
    () async {
      final (_, settings, platform, controller) = await setup();
      settings.granted = false;
      settings.training = true;
      await controller.refresh();
      expect(platform.running, isFalse);
      expect(controller.snapshot['state'], 'consent_required');
    },
  );

  test('permission denial cannot become a successful capture', () async {
    final (_, _, platform, controller) = await setup();
    platform.permission = 'denied';
    await controller.refresh();
    expect(platform.running, isFalse);
    expect(controller.snapshot['permission'], 'denied');
  });

  test('missing or expired focus never starts monitoring', () async {
    final (h, _, platform, controller) = await setup(start: false);
    await controller.refresh();
    expect(platform.running, isFalse);
    await h.sessions.start(focusPlan());
    h.server.time = h.server.time.add(const Duration(minutes: 31));
    await controller.refresh();
    expect(platform.running, isFalse);
    expect(h.sessions.usageCaptureWorkEnd, isNull);
  });

  test('pause, rest and finish stop capture; resume creates a valid new work segment', () async {
    final (h, _, platform, controller) = await setup();
    controller.attach();
    await controller.refresh();
    expect(platform.running, isTrue);
    h.server.time = h.server.time.add(const Duration(seconds: 15));
    await h.sessions.event('pause');
    await controller.refresh();
    expect(platform.running, isFalse);
    await h.sessions.event('resume');
    await controller.refresh();
    expect(platform.running, isTrue);
    h.server.time = h.server.time.add(const Duration(minutes: 31));
    await h.sessions.settleDeadline();
    await controller.refresh();
    expect(h.sessions.inRest, isTrue);
    expect(platform.running, isFalse);
    final plan = h.sessions.plan;
    await h.sessions.nextBlock();
    await controller.refresh();
    expect(platform.running, isFalse);
    expect(h.sessions.ended, isTrue);
    await h.sessions.dismiss();
    await h.sessions.start(plan);
    await controller.refresh();
    expect(platform.running, isTrue);
    await h.sessions.finish(abandoned: true);
    await controller.refresh();
    expect(platform.running, isFalse);
  });

  test('a lost focus start response cannot enable native capture', () async {
    final (h, _, platform, controller) = await setup(start: false);
    h.server.loseResponse = 'start';
    await h.sessions.start(focusPlan());
    await controller.refresh();
    expect(h.sessions.pending, isTrue);
    expect(platform.running, isFalse);
  });

  test(
    'offline consent confirmation stops an already running capture',
    () async {
      final (_, settings, platform, controller) = await setup();
      await controller.refresh();
      settings.offline = true;
      await controller.refresh();
      expect(platform.running, isFalse);
      expect(controller.snapshot['state'], 'confirmation_required');
      expect(controller.error, isNotNull);
    },
  );

  test(
    'a delayed consent response does not override an explicit local pause',
    () async {
      final (_, settings, platform, controller) = await setup();
      await controller.refresh();
      final delayed = Completer<List<Json>>();
      settings.waitForConsent = delayed;
      final refresh = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      await controller.pause();
      delayed.complete([
        {'consent_type': 'usage_metrics_processing', 'is_active': true},
      ]);
      await refresh;
      expect(platform.running, isFalse);
      expect(platform.paused, isTrue);
      settings.waitForConsent = null;
      await controller.refresh();
      expect(platform.running, isFalse);
    },
  );

  test(
    'a newer revocation guard cannot be undone by an in-flight grant',
    () async {
      final (_, settings, platform, controller) = await setup();
      await controller.refresh();
      await controller.pause();
      final delayed = Completer<List<Json>>();
      settings.waitForConsent = delayed;
      final resume = controller.resume();
      await Future<void>.delayed(Duration.zero);
      platform.paused = true;
      platform.pauseVersion++;
      settings.waitForConsent = null;
      delayed.complete([
        {'consent_type': 'usage_metrics_processing', 'is_active': true},
      ]);
      await resume;
      expect(platform.paused, isTrue);
      expect(platform.running, isFalse);
      await controller.resume();
      expect(platform.running, isTrue);
    },
  );

  test(
    'background refresh can renew an existing service but cannot start one',
    () async {
      final (_, _, platform, controller) = await setup();
      controller.foreground = false;
      await controller.refresh();
      expect(platform.running, isFalse);
      controller.foreground = true;
      await controller.refresh();
      controller.foreground = false;
      await controller.refresh();
      expect(platform.running, isTrue);
    },
  );

  test(
    'idle focus reconciliation preserves authorized daily capture',
    () async {
      final (h, settings, platform, controller) = await setup(start: false);
      settings.general = true;
      settings.generalEnabled = true;
      controller.attach();
      await controller.refresh();
      expect(platform.running, isTrue);
      controller.lifecycle(false);
      platform.calls.clear();

      // Home performs this read when the user returns from another app.
      await h.sessions.restore();
      await controller.refresh();
      expect(platform.running, isTrue);
      expect(platform.calls.where((call) => call['method'] == 'stop'), isEmpty);

      // An actual focus write must still close the daily partition.
      controller.lifecycle(true);
      platform.calls.clear();
      await h.sessions.start(focusPlan());
      await controller.refresh();
      expect(
        platform.calls.where((call) => call['method'] == 'stop'),
        isNotEmpty,
      );
      expect(platform.lastPolicy?['focus_id'], sessionId);
    },
  );

  test(
    'read reconciliation preserves capture through background and return',
    () async {
      final server = DeferredFocusServer();
      final (h, _, platform, controller) = await setup(server: server);
      controller.attach();
      await controller.refresh();
      controller.lifecycle(false);
      platform.calls.clear();
      server.readGate = Completer<void>();
      final restoring = h.sessions.retry();
      await Future<void>.delayed(Duration.zero);
      expect(h.sessions.busy, isTrue);
      expect(h.sessions.usageCaptureWorkEnd, isNotNull);
      expect(platform.running, isTrue);
      await controller.refresh();
      expect(platform.running, isTrue);
      expect(platform.lastPolicy!['foreground'], isFalse);
      controller.lifecycle(true);
      server.readGate!.complete();
      await restoring;
      await controller.refresh();
      expect(platform.running, isTrue);
      expect(platform.calls.where((call) => call['method'] == 'stop'), isEmpty);
    },
  );

  test(
    'a server pause discovered during reconciliation still stops capture',
    () async {
      final (h, _, platform, controller) = await setup();
      controller.attach();
      await controller.refresh();
      h.server.time = h.server.time.add(const Duration(seconds: 10));
      h.server.events.add({
        'action': 'pause',
        'phase_after': 'paused_work',
        'occurred_at': h.server.time.toIso8601String(),
      });
      h.server.session!['phase'] = 'paused_work';
      await h.sessions.retry();
      await controller.refresh();
      expect(platform.running, isFalse);
      expect(h.sessions.usageCaptureWorkEnd, isNull);
    },
  );

  test(
    'a pending pause stops background capture despite a failed request',
    () async {
      final (h, _, platform, controller) = await setup();
      controller.attach();
      await controller.refresh();
      controller.lifecycle(false);
      h.server.rejectEvent = 503;
      await h.sessions.event('pause');
      await controller.refresh();
      expect(h.sessions.pending, isTrue);
      expect(platform.running, isFalse);
      expect(platform.serviceAlive, isFalse);
      await h.sessions.retry();
      await controller.refresh();
      expect(platform.running, isFalse);
    },
  );

  test(
    'profile changes cannot apply the previous profile consent response',
    () async {
      final (h, settings, platform, controller) = await setup();
      controller.attach();
      await controller.refresh();
      final delayed = Completer<List<Json>>();
      settings.waitForConsent = delayed;
      final old = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      settings.granted = false;
      settings.waitForConsent = null;
      h.server.profile = 'other-profile';
      h.api.sessions.invalidate();
      await h.api.sessions.startNew();
      await h.api.sessions.connect();
      delayed.complete([
        {'consent_type': 'usage_metrics_processing', 'is_active': true},
      ]);
      await old;
      await controller.refresh();
      expect(platform.running, isFalse);
      expect(platform.lastPolicy!['owner'], endsWith('#other-profile'));
      settings.granted = true;
      await controller.refresh();
      expect(
        platform.running,
        isFalse,
      ); // The previous profile's focus cannot be reused.
      expect(platform.lastPolicy!['focus_id'], isNull);
    },
  );

  test('losing the local credential stops capture and clears the previous snapshot', () async {
    final (h, _, platform, controller) = await setup();
    await controller.refresh();
    expect(platform.running, isTrue);
    await h.api.sessions.forgetDeletedProfile();
    await controller.refresh();
    expect(platform.running, isFalse);
    expect(controller.snapshot['state'], 'session_required');
    expect(controller.snapshot['windows'], isNull);
  });

  testWidgets(
    'Android usage access shows the real grant after returning from Settings',
    (tester) async {
      final platform = UsagePlatform()..permission = 'denied';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: UsageAccessTile(platform: platform)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('No concedido.'), findsOneWidget);
      await tester.tap(find.text('Ajustes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No concedido.'), findsOneWidget);
      platform.permission = 'granted';
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('Concedido por Android.'), findsOneWidget);
    },
  );

  testWidgets('privacy hides capture diagnostics without changing consent', (
    tester,
  ) async {
    final server = SettingsServer();
    await server.api.sessions.connect();
    final controller = UsageCaptureController(
      settings: server.settings,
      focus: FocusHarness(FocusServer()).sessions,
      platform: UsagePlatform(),
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraApiSettingsPage(
          settings: server.settings,
          usageCapture: controller,
          section: ApiSettingsSection.privacy,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('usage-capture-state')), findsNothing);
    expect(find.byKey(const Key('capture-info')), findsNothing);
    expect(find.byKey(const Key('usage-capture-state')), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(server.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a native failure does not prevent revoking server consent', (
    tester,
  ) async {
    final server = SettingsServer();
    await server.api.sessions.connect();
    server.consent['usage_metrics_processing'] = true;
    final focus = FocusHarness(FocusServer()).sessions;
    final platform = UsagePlatform()..failPause = true;
    final controller = UsageCaptureController(
      settings: server.settings,
      focus: focus,
      platform: platform,
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraApiSettingsPage(
          settings: server.settings,
          usageCapture: controller,
          section: ApiSettingsSection.privacy,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('consent-usage_metrics_processing')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('settings-save'));
    await tester.scrollUntilVisible(
      save,
      250,
      scrollable: find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(server.consent['usage_metrics_processing'], isFalse);
    expect(platform.running, isFalse);
    expect(
      tester.widget<Text>(find.byKey(const Key('settings-error'))).data,
      contains('El consentimiento se revocó en el servidor'),
    );
    expect(find.text('Ajustes guardados'), findsNothing);
  });

  testWidgets(
    'revocation stops local capture even if saving server consent fails',
    (tester) async {
      final server = SettingsServer();
      await server.api.sessions.connect();
      server.consent['usage_metrics_processing'] = true;
      final focus = FocusHarness(FocusServer()).sessions;
      final platform = UsagePlatform();
      final controller = UsageCaptureController(
        settings: server.settings,
        focus: focus,
        platform: platform,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraApiSettingsPage(
            settings: server.settings,
            usageCapture: controller,
            section: ApiSettingsSection.privacy,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('consent-usage_metrics_processing')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();
      server.offline = true;
      final save = find.byKey(const Key('settings-save'));
      await tester.scrollUntilVisible(
        save,
        250,
        scrollable: find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(platform.paused, isTrue);
      expect(platform.running, isFalse);
      expect(
        tester.widget<Text>(find.byKey(const Key('settings-error'))).data,
        contains('No pudimos conectar con el servidor.'),
      );
      expect(find.text('Ajustes guardados'), findsNothing);
    },
  );
}
