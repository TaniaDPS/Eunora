import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

typedef UsageJson = Map<String, dynamic>;

/// The channel returns category aggregates only. No transport to the API here.
class AndroidUsageCapture {
  const AndroidUsageCapture();
  static const channel = MethodChannel('eunora/usage_capture');
  static const backgroundChannel = MethodChannel('eunora/usage_background');

  /// Driven by the existing foreground Android capture service, not a widget.
  void onBackgroundTick(Future<void> Function()? sync) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    backgroundChannel.setMethodCallHandler(
      sync == null
          ? null
          : (call) async {
              if (call.method == 'sync') await sync();
            },
    );
  }

  void onConfirmationNeeded(Future<void> Function()? confirm) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    channel.setMethodCallHandler(
      confirm == null
          ? null
          : (call) async {
              if (call.method == 'confirmPolicy') await confirm();
            },
    );
  }

  Future<UsageJson> invoke(String method, [UsageJson? arguments]) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return {
        'state': 'unsupported',
        'permission': 'unsupported',
        'running': false,
      };
    }
    try {
      final result = await channel.invokeMapMethod<String, dynamic>(
        method,
        arguments,
      );
      return result ?? {};
    } on MissingPluginException {
      return {
        'state': 'unsupported',
        'permission': 'unsupported',
        'running': false,
      };
    }
  }

  Future<UsageJson> status([String? owner]) =>
      invoke('status', {'owner': ?owner});
  Future<void> openSettings() async {
    await invoke('openSettings');
  }

  Future<void> stop(DateTime at) async {
    await invoke('stop', {'at_ms': at.millisecondsSinceEpoch});
  }

  Future<void> waitForConsent() async {
    await invoke('waitForConsent');
  }

  Future<void> forget(String owner) async {
    await invoke('forget', {'owner': owner});
  }

  Future<void> pause(String owner, bool value, {int? expectedVersion}) async {
    await invoke('pause', {
      'owner': owner,
      'paused': value,
      'expected_pause_version': expectedVersion,
    });
  }

  Future<UsageJson> configure({
    required String owner,
    required bool allowed,
    required bool foreground,
    String? focusId,
    DateTime? workEnd,
    bool generalUsage = false,
  }) => invoke('configure', {
    'owner': owner,
    'allowed': allowed,
    'foreground': foreground,
    'focus_id': focusId,
    'work_end_ms': workEnd?.millisecondsSinceEpoch,
    if (generalUsage) 'general_usage': true,
  });
}
