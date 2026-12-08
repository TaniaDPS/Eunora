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
    this.onBackgroundSync,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final ApiSettings settings;
  final ApiFocusSessions focus;
  final AndroidUsageCapture platform;
  final UsageMetricUploader? uploader;
  final Future<void> Function()? onBackgroundSync;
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
  bool _backgroundRunning = false;
  int? _refreshRevision;

  // Debug-only, no identifiers, credentials, app names or usage events.
  void _trace(String message) {
    if (kDebugMode) debugPrint('[EunoraUsage] $message');
  }

  String _failureLabel(Object failure) => failure is ApiException
      ? 'ApiException HTTP ${failure.status ?? "sin respuesta"}'
      : failure.runtimeType.toString();

  void attach() {
    if (_disposed) return;
    if (_attached) return;
    _attached = true;
    _trace("Controlador conectado; foreground=$foreground");
    platform.onConfirmationNeeded(refresh);
    platform.onBackgroundTick(backgroundTick);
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
    platform.onBackgroundTick(null);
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
      // Home refreshes the focus journal on every return to the app. A read
      // of an idle/finished journal must not cut an authorized daily window.
      // Actual writes, pending transitions and discovered work still stop it.
      if (!focus.suspendsUsageCapture &&
          !focus.pending &&
          !focus.blocked &&
          focus.ended &&
          snapshot['capture_context'] == 'general_usage_v1' &&
          snapshot['general_authorized'] == true &&
          snapshot['general_available'] == true) {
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

  /// The native service invokes this after collecting an aggregate window.
  /// The uploader still verifies current consent, profile and rate limits.
  Future<void> backgroundTick() async {
    if (!_attached || _disposed || foreground || _backgroundRunning) return;
    _backgroundRunning = true;
    final revision = _revision;
    try {
      await poll();
      if (_attached && !_disposed && !foreground && revision == _revision) {
        await uploader?.refresh();
      }
    } finally {
      try {
        // Delivery has its own current profile/consent checks. A concurrent
        // capture policy renewal must not starve a pending intervention.
        if (_attached && !_disposed && !foreground) {
          await onBackgroundSync?.call();
        }
      } finally {
        _backgroundRunning = false;
      }
    }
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

  /// Recheck capture, then wait for the eligible upload attempt before a report.
  /// The uploader still enforces consent, ownership, retry and rate limits.
  Future<void> refreshForAnalytics() async {
    await refresh();
    if (_disposed) return;
    await uploader?.refresh();
  }

  Future<void> _refresh(int revision) async {
    String? checkedPermission;
    try {
      final api = settings.api;
      final profile = await api.sessions.localProfileId();
      if (revision != _revision) return;
      if (profile == null) {
        _trace("Sin sesión local; captura detenida");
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
      checkedPermission = access['permission'] as String?;
      if (access['state'] == 'unsupported') {
        _trace('Canal nativo no disponible');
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
      final expanded = ApiSettings.hasGeneralUsageConsent(state);
      final devicePermissionGranted = checkedPermission == 'granted';
      _trace(
        'Consentimiento: active=${state?['is_active']} '
        'current=${state?['is_current']} expanded=$expanded '
        'permission=$checkedPermission',
      );
      // Server capability is independent of consent. Fail closed on an unknown flag.
      var generalAvailable = false;
      if (expanded) {
        try {
          generalAvailable = await settings.generalUsageAvailable();
          _trace('Servidor permite uso cotidiano=$generalAvailable');
        } catch (failure) {
          _trace('Consulta de disponibilidad falló: ${_failureLabel(failure)}');
        }
      }
      if (revision != _revision ||
          profile != await api.sessions.localProfileId()) {
        return;
      }
      final revocationPending =
          await api.operations?.consentRevocationPending(
            'usage_metrics_processing',
          ) ??
          false;
      if (revision != _revision ||
          profile != await api.sessions.localProfileId()) {
        return;
      }
      final workEnd = focus.usageCaptureOwner == profile
          ? focus.usageCaptureWorkEnd
          : null;
      final general =
          allowed &&
          expanded &&
          generalAvailable &&
          devicePermissionGranted &&
          workEnd == null &&
          !focus.pending &&
          !focus.blocked &&
          !focus.suspendsUsageCapture &&
          focus.phase != 'work';
      // Recover a local privacy guard left by an older failed revocation once
      // the server confirms the consent again. This is safe because the server
      // state above is checked first and the native version prevents races.
      if (general &&
          allowed &&
          access['paused'] == true &&
          (access['pause_version'] as int? ?? 0) == 0) {
        await platform.pause(
          owner,
          false,
          expectedVersion: access['pause_version'] as int?,
        );
      }
      _trace(
        'Decisión: general=$general allowed=$allowed '
        'revocationPending=$revocationPending workActive=${workEnd != null} '
        'focusPending=${focus.pending} focusBlocked=${focus.blocked} '
        'focusSuspends=${focus.suspendsUsageCapture} phase=${focus.phase} '
        'foreground=$foreground',
      );
      _owner = owner;
      // El permiso del sistema no basta: fuera de Enfoque también debemos
      // tener consentimiento vigente y ninguna revocación pendiente.
      final captureAllowed =
          devicePermissionGranted && allowed && !revocationPending;
      final captured = await platform.configure(
        owner: owner,
        allowed: captureAllowed,
        generalUsage: general,
        foreground: foreground,
        focusId: workEnd == null ? null : focus.usageCaptureSessionId,
        workEnd: workEnd,
      );
      if (revision != _revision) return;
      _trace(
        'Android configure: state=${captured['state']} '
        'running=${captured['running']} permission=${captured['permission']}',
      );
      snapshot = {
        ...captured,
        'general_authorized': expanded,
        'general_available': generalAvailable,
      };
      error = null;
      notifyListeners();
      _upload();
    } catch (failure) {
      if (revision != _revision) return;
      _trace("Confirmación falló: ${_failureLabel(failure)}");
      if (failure is ApiException &&
          (failure.status == null ||
              failure.status == 429 ||
              failure.status! >= 500)) {
        await platform.waitForConsent().catchError((Object _) {});
      } else {
        await platform.stop(now()).catchError((Object _) {});
      }
      if (revision != _revision || _disposed) return;
      snapshot = {
        ...snapshot,
        'permission': checkedPermission ?? 'unknown',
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
      _trace(
        'Android status: state=${value['state']} '
        'running=${value['running']} permission=${value['permission']} '
        'leaseValid=${value['lease_valid']} '
        'windows=${(value['windows'] as List?)?.length ?? 0}',
      );
      snapshot = {...snapshot, ...value};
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
