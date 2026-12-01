import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/api_focus_sessions.dart';
import '../api/api_settings.dart';
import 'android_usage_capture.dart';
import 'usage_metric_uploader.dart';

/// Fresh consent authorizes a short native lease; stopping never waits for HTTP.
class UsageCaptureController extends ChangeNotifier {
  UsageCaptureController({
    required this.settings,
    required this.focus,
    this.platform = const AndroidUsageCapture(),
    this.uploader,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final ApiSettings settings;
  final ApiFocusSessions focus;
  final AndroidUsageCapture platform;
  final UsageMetricUploader? uploader;
  final DateTime Function() now;
  UsageJson snapshot = {
    'state': 'checking',
    'permission': 'unknown',
    'running': false,
  };
  Timer? _timer;
  int _revision = 0;
  int _ticks = 0;
  bool _attached = false;
  bool _disposed = false;
  bool foreground = true;
  String? _owner;
  String? error;
  Future<void>? _refreshing;
  int? _refreshRevision;

  void attach() {
    if (_disposed) return;
    if (_attached) return;
    _attached = true;
    platform.onConfirmationNeeded(refresh);
    uploader?.addListener(_uploadChanged);
    uploader?.attach();
    focus.addListener(_focusChanged);
    settings.api.sessions.addListener(_sessionChanged);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (++_ticks % 4 == 0) {
        refresh();
      } else {
        poll();
      }
    });
    refresh();
  }

  void detach() {
    _revision++;
    uploader?.detach();
    if (!_attached) return;
    _attached = false;
    platform.onConfirmationNeeded(null);
    _timer?.cancel();
    uploader?.removeListener(_uploadChanged);
    focus.removeListener(_focusChanged);
    settings.api.sessions.removeListener(_sessionChanged);
    platform.stop(now()).catchError((Object _) {});
  }

  void _focusChanged() {
    if (focus.busy) {
      _revision++;
      if (!focus.suspendsUsageCapture && focus.usageCaptureWorkEnd != null) {
        return;
      }
      uploader?.invalidate();
      snapshot = {...snapshot, 'running': false, 'state': 'checking'};
      notifyListeners();
      platform.stop(now()).catchError((Object _) {});
    } else {
      refresh();
    }
  }

  void _sessionChanged() {
    _revision++;
    uploader?.invalidate();
    _owner = null;
    snapshot = {'state': 'checking', 'permission': 'unknown', 'running': false};
    notifyListeners();
    platform.stop(now()).catchError((Object _) {});
    refresh();
  }

  void lifecycle(bool visible) {
    foreground = visible;
    if (visible) refresh();
  }

  void _uploadChanged() {
    if (!_disposed) notifyListeners();
  }

  void _upload() {
    final upload = uploader;
    if (upload != null) unawaited(upload.refresh());
  }

  Future<void> refresh() {
    if (_disposed) return Future.value();
    if (_refreshing != null && _refreshRevision == _revision) {
      return _refreshing!;
    }
    final revision = ++_revision;
    _refreshRevision = revision;
    late final Future<void> operation;
    operation = _refresh(revision).whenComplete(() {
      if (identical(_refreshing, operation)) _refreshing = null;
    });
    _refreshing = operation;
    return operation;
  }

  Future<void> _refresh(int revision) async {
    try {
      final api = settings.api;
      final profile = await api.sessions.localProfileId();
      if (revision != _revision) return;
      if (profile == null) {
        _owner = null;
        snapshot = {
          'state': 'session_required',
          'permission': 'unknown',
          'running': false,
        };
        await platform.stop(now());
        if (revision == _revision) notifyListeners();
        return;
      }
      final owner = '${api.transport.baseUrl}#$profile';
      final access = await platform.status();
      if (revision != _revision) return;
      if (access['state'] == 'unsupported') {
        snapshot = access;
        error = null;
        notifyListeners();
        return;
      }
      final consents = await settings.consents();
      final currentProfile = await api.sessions.localProfileId();
      if (revision != _revision || profile != currentProfile) {
        return;
      }
      final state = consents
          .where((value) => value['consent_type'] == 'usage_metrics_processing')
          .firstOrNull;
      final allowed =
          state?['is_active'] == true && state?['is_current'] == true;
      final workEnd = focus.usageCaptureOwner == profile
          ? focus.usageCaptureWorkEnd
          : null;
      _owner = owner;
      final captured = await platform.configure(
        owner: owner,
        allowed: allowed,
        foreground: foreground,
        focusId: workEnd == null ? null : focus.usageCaptureSessionId,
        workEnd: workEnd,
      );
      if (revision != _revision) return;
      snapshot = captured;
      error = null;
      notifyListeners();
      _upload();
    } catch (failure) {
      if (revision != _revision) return;
      if (failure is ApiException &&
          (failure.status == null ||
              failure.status == 429 ||
              failure.status! >= 500)) {
        await platform.waitForConsent().catchError((Object _) {});
      } else {
        await platform.stop(now()).catchError((Object _) {});
      }
      snapshot = {
        ...snapshot,
        'running': false,
        'state': 'confirmation_required',
      };
      error = 'No pudimos confirmar permiso y consentimiento. La captura está detenida; reintenta.';
      notifyListeners();
    }
  }

  Future<void> poll() async {
    if (_disposed) return;
    final revision = _revision;
    try {
      final value = await platform.status(_owner);
      if (revision != _revision) return;
      snapshot = value;
      notifyListeners();
      _upload();
    } catch (_) {
      if (revision != _revision) return;
      snapshot = {...snapshot, 'running': false, 'state': 'unavailable'};
      error = 'No pudimos consultar la cobertura de captura.';
      notifyListeners();
    }
  }

  Future<void> pause() async {
    if (_disposed) return;
    _revision++;
    uploader?.invalidate();
    Object? failure;
    try {
      await platform.stop(now());
    } catch (error) {
      failure = error;
    }
    final profile = await settings.api.sessions.localProfileId();
    if (profile != null) {
      _owner = '${settings.api.transport.baseUrl}#$profile';
      try {
        await platform.pause(_owner!, true);
        failure = null;
      } catch (error) {
        failure = error;
      }
    }
    await poll();
    if (failure != null) throw failure;
  }

  Future<void> resume() async {
    if (_disposed) return;
    final revision = ++_revision;
    final profile = await settings.api.sessions.localProfileId();
    if (profile == null) return;
    final owner = '${settings.api.transport.baseUrl}#$profile';
    final initial = await platform.status(owner);
    // The server choice must be confirmed before removing the local stop guard.
    final consent = (await settings.consents())
        .where((value) => value['consent_type'] == 'usage_metrics_processing')
        .firstOrNull;
    final currentProfile = await settings.api.sessions.localProfileId();
    if (revision != _revision || profile != currentProfile) {
      return;
    }
    if (consent?['is_active'] != true || consent?['is_current'] != true) {
      await refresh();
      return;
    }
    await platform.pause(
      owner,
      false,
      expectedVersion: initial['pause_version'] as int?,
    );
    await refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    detach();
    uploader?.dispose();
    super.dispose();
  }
}
