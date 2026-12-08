import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../api/api_focus_sessions.dart';
import '../api/api_settings.dart';
import 'android_usage_capture.dart';

/// A purpose-specific journal: immutable metric bodies, partitioned by API/profile.
class UsageMetricUploader extends ChangeNotifier {
  UsageMetricUploader({
    required this.settings,
    required this.focus,
    this.platform = const AndroidUsageCapture(),
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  static const retention = Duration(hours: 24);
  // Focus metrics keep their five-minute grouping for the API contract.
  static const groupDuration = Duration(minutes: 5);
  // Daily usage is published in shorter windows so Analítica feels current.
  static const generalGroupDuration = Duration(minutes: 1);
  static const spacing = Duration(
    seconds: 16,
  ); // <=225 attempts/hour, below 240.
  static const maxPending = 4096;
  static const categories = {
    'study',
    'work',
    'social',
    'video',
    'entertainment',
    'communication',
    'wellbeing',
    'rest',
    'other',
    'unknown',
  };
  static final _uuid = RegExp(
    r'^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$',
  );

  final ApiSettings settings;
  final ApiFocusSessions focus;
  final AndroidUsageCapture platform;
  final DateTime Function() now;
  ApiClient get api => settings.api;
  Json snapshot = {
    'state': 'checking',
    'pending': 0,
    'confirmed': 0,
    'expired': 0,
  };
  String? error;
  int _bufferedWindows = 0;
  String? _key;
  Json? _saved;
  Future<void>? _running;
  Timer? _wake;
  int _revision = 0;
  bool _attached = false;
  bool _disposed = false;

  List<Json> get _pending => (_saved!['pending'] as List).cast<Json>();
  Json get _seen => _saved!['seen'] as Json;

  void attach() {
    _attached = true;
  }

  void invalidate() {
    _revision++;
    _wake?.cancel();
    _wake = null;
  }

  void detach() {
    _attached = false;
    invalidate();
  }

  Future<void> forgetLocalState() async {
    detach();
    await _running;
    _saved = null;
    _key = null;
    error = null;
    snapshot = {
      'state': 'session_required',
      'pending': 0,
      'confirmed': 0,
      'expired': 0,
    };
    notifyListeners();
  }

  Future<void> refresh() {
    if (_disposed) return Future.value();
    return _running ??= _run().whenComplete(() => _running = null);
  }

  Future<void> retry() async {
    await refresh();
    if (_saved?['blocked'] != null) {
      _saved!['blocked'] = null;
      try {
        await _save();
      } catch (_) {
        _publish('storage_error');
        return;
      }
      await refresh();
    }
  }

  void _publish(String state) {
    if (_disposed) return;
    snapshot = {
      'state': state,
      'pending': (_saved?['pending'] as List?)?.length ?? 0,
      'buffered_windows': _bufferedWindows,
      'confirmed': _saved?['confirmed'] ?? 0,
      'expired': _saved?['expired'] ?? 0,
      'next_attempt_ms': _saved?['next_at'],
    };
    notifyListeners();
  }

  Future<void> _load(String profile) async {
    final key = 'eunora.usage-outbox.${api.transport.baseUrl}.$profile';
    _saved = null;
    _key = key;
    final storage = await SharedPreferences.getInstance();
    await storage.reload();
    final raw = storage.getString(key);
    final Json value = raw == null
        ? {
            'version': 1,
            'pending': <Json>[],
            'seen': <String, dynamic>{},
            'confirmed': 0,
            'expired': 0,
            'next_at': 0,
            'discard_before': 0,
            'blocked': null,
          }
        : jsonDecode(raw) as Json;
    if (value['version'] != 1 ||
        value['pending'] is! List ||
        value['seen'] is! Json ||
        (value['pending'] as List).length > maxPending ||
        [
          'confirmed',
          'expired',
          'next_at',
          'discard_before',
        ].any((name) => value[name] is! int || (value[name] as int) < 0)) {
      throw const FormatException('Invalid usage journal');
    }
    for (final op in value['pending'] as List) {
      if (op is! Json ||
          op['body'] is! Json ||
          op['end_ms'] is! int ||
          op['attempts'] is! int ||
          !_validBody(op['body'] as Json)) {
        throw const FormatException('Invalid pending metric');
      }
    }
    if ((value['seen'] as Json).values.any((v) => v is! int) ||
        (value['blocked'] != null && value['blocked'] is! int)) {
      throw const FormatException('Invalid source receipt');
    }
    _key = key;
    _saved = value;
  }

  bool _validBody(Json body) {
    const allowed = {
      'client_metric_id',
      'capture_context',
      'focus_session_id',
      'observed_category',
      'category_taxonomy_version',
      'window_start',
      'window_end',
      'observed_duration_seconds',
      'opening_count',
      'coverage_complete',
    };
    final start = DateTime.tryParse(body['window_start'] as String? ?? '');
    final end = DateTime.tryParse(body['window_end'] as String? ?? '');
    return body.keys.toSet().difference(allowed).isEmpty &&
        (body['capture_context'] == null ||
            (body['capture_context'] == 'general_usage_v1' &&
                body['focus_session_id'] == null)) &&
        _uuid.hasMatch(body['client_metric_id'] as String? ?? '') &&
        categories.contains(body['observed_category']) &&
        body['category_taxonomy_version'] == 'categories-provisional-v1' &&
        body['observed_duration_seconds'] is int &&
        body['opening_count'] is int &&
        body['coverage_complete'] is bool &&
        (body['opening_count'] as int) >= 0 &&
        (body['opening_count'] as int) <= 10000 &&
        (body['observed_duration_seconds'] as int) >= 0 &&
        start != null &&
        end != null &&
        end.isAfter(start) &&
        end.difference(start) <= retention &&
        (body['observed_duration_seconds'] as int) <=
            end.difference(start).inSeconds + 1 &&
        (body['focus_session_id'] == null ||
            _uuid.hasMatch(body['focus_session_id'] as String? ?? ''));
  }

  Future<void> _save() async {
    final storage = await SharedPreferences.getInstance();
    try {
      if (!await storage.setString(_key!, jsonEncode(_saved))) {
        throw StateError('Usage journal could not be persisted');
      }
    } catch (_) {
      // Never send from in-memory state whose durability is uncertain.
      _saved = null;
      rethrow;
    }
  }

  Future<bool> _current(int revision, String profile) async {
    final current = await api.sessions.localProfileId();
    return !_disposed &&
        revision == _revision &&
        current == profile &&
        !api.sessions.canStartNew;
  }

  void _schedule() {
    _wake?.cancel();
    if (!_attached ||
        _disposed ||
        _saved == null ||
        _pending.isEmpty ||
        _saved!['blocked'] != null) {
      return;
    }
    final due = DateTime.fromMillisecondsSinceEpoch(_saved!['next_at'] as int);
    final delay = due.difference(now());
    _wake = Timer(delay < spacing ? spacing : delay, () {
      refresh();
    });
  }

  Future<void> _run() async {
    _bufferedWindows = 0;
    final revision = _revision;
    try {
      final profile = await api.sessions.localProfileId();
      if (profile == null || api.sessions.canStartNew) {
        _publish('session_required');
        return;
      }
      await _load(profile);
      if (!await _current(revision, profile)) return;
      final access = await platform.status('${api.transport.baseUrl}#$profile');
      if (!await _current(revision, profile)) return;
      if (access['state'] == 'unsupported') {
        _publish('unsupported');
        return;
      }
      if (access['state'] == 'profile_changed') {
        _publish('session_required');
        return;
      }
      final cutoff = now().subtract(retention).millisecondsSinceEpoch;
      final expired = _pending
          .where((op) => (op['end_ms'] as int) <= cutoff)
          .length;
      if (_pending.isNotEmpty && (_pending.first['end_ms'] as int) <= cutoff) {
        _saved!['blocked'] = null;
      }
      _saved!['pending'] = _pending
          .where((op) => (op['end_ms'] as int) > cutoff)
          .toList();
      _saved!['expired'] = (_saved!['expired'] as int) + expired;
      _seen.removeWhere((_, end) => (end as int) <= cutoff);
      final states = await settings.consents();
      if (!await _current(revision, profile)) return;
      if (await api.operations?.consentRevocationPending(
            'usage_metrics_processing',
          ) ==
          true) {
        await _save();
        _publish('consent_pending');
        return;
      }
      final consent = states
          .where((s) => s['consent_type'] == 'usage_metrics_processing')
          .firstOrNull;
      if (consent?['is_active'] != true || consent?['is_current'] != true) {
        _saved!['pending'] = <Json>[];
        _saved!['seen'] = <String, dynamic>{};
        _saved!['discard_before'] = now().millisecondsSinceEpoch;
        _saved!['blocked'] = null;
        await _save();
        _publish('consent_required');
        return;
      }
      if (access['permission'] != 'granted') {
        await _save();
        _publish('permission_required');
        return;
      }
      if (access['paused'] == true) {
        await _save();
        _publish('paused');
        return;
      }
      if ((focus.usageCaptureOwner != null &&
              focus.usageCaptureOwner != profile) ||
          focus.pending ||
          focus.blocked ||
          focus.suspendsUsageCapture) {
        await _save();
        _publish('focus_pending');
        return;
      }
      final expanded = ApiSettings.hasGeneralUsageConsent(consent);
      var generalAvailable = false;
      if (expanded) {
        try {
          generalAvailable = await settings.generalUsageAvailable();
        } catch (_) {
          await _save();
          error = 'No pudimos confirmar la disponibilidad del uso cotidiano.';
          _publish('waiting');
          _schedule();
          return;
        }
      }
      if (!await _current(revision, profile)) return;
      // The server's current consent is authoritative. A stale local queue
      // entry must not block uploads after the user has granted consent again.
      final grant = DateTime.tryParse(consent?['occurred_at'] as String? ?? '');
      if (grant == null) throw const FormatException('Consent date is missing');
      final lowerBound = max(
        _saved!['discard_before'] as int,
        grant.millisecondsSinceEpoch,
      );
      // Also discard older queued bodies when a new grant follows an offline revocation.
      final oldHead = _pending.firstOrNull;
      _saved!['pending'] = _pending
          .where(
            (op) =>
                !DateTime.parse((op['body'] as Json)['window_start'] as String)
                    .isBefore(DateTime.fromMillisecondsSinceEpoch(lowerBound)),
          )
          .toList();
      // Scope loss or disabled operational flag discards incompatible general bodies.
      if (!generalAvailable) {
        _saved!['pending'] = _pending
            .where(
              (op) =>
                  (op['body'] as Json)['capture_context'] != 'general_usage_v1',
            )
            .toList();
      }
      if (oldHead != _pending.firstOrNull) _saved!['blocked'] = null;
      _stage(access, lowerBound, generalAvailable: generalAvailable);
      await _save(); // IDs and exact bodies are durable before any POST.
      if (!await _current(revision, profile)) return;
      if (_saved!['blocked'] != null) {
        _publish('conflict');
        return;
      }
      if (_pending.isEmpty) {
        error = null;
        _publish('idle');
        return;
      }
      if (now().millisecondsSinceEpoch < (_saved!['next_at'] as int)) {
        _publish('waiting');
        _schedule();
        return;
      }
      final op = _pending.first;
      final body = op['body'] as Json;
      _saved!['next_at'] = now().add(spacing).millisecondsSinceEpoch;
      await _save();
      if (!await _current(revision, profile)) return;
      if (focus.pending || focus.blocked || focus.suspendsUsageCapture) return;
      _publish('sending');
      final response = await api.request(
        'POST',
        'usage-metrics',
        body: body,
        expectedProfileId: profile,
      );
      if (!await _current(revision, profile)) return;
      if (response is! Json ||
          response['metric'] is! Json ||
          (response['metric'] as Json)['client_metric_id'] !=
              body['client_metric_id']) {
        throw const ApiException(
          502,
          'El servidor no confirmó la misma métrica.',
        );
      }
      final metric = response['metric'] as Json;
      if (body['capture_context'] == 'general_usage_v1' &&
          metric['context_type'] != 'general_usage_v1') {
        throw const ApiException(502, 'El servidor confirmó otro contexto.');
      }
      for (final field in ['window_start', 'window_end']) {
        if (DateTime.tryParse(metric[field] as String? ?? '') !=
            DateTime.parse(body[field] as String)) {
          throw const ApiException(502, 'El servidor confirmó otro intervalo.');
        }
      }
      for (final field in [
        'focus_session_id',
        'observed_category',
        'category_taxonomy_version',
        'observed_duration_seconds',
        'opening_count',
        'coverage_complete',
      ]) {
        if (metric[field] != body[field]) {
          throw const ApiException(502, 'El servidor confirmó otro contenido.');
        }
      }
      _saved!['pending'] = _pending.skip(1).toList();
      _saved!['confirmed'] = (_saved!['confirmed'] as int) + 1;
      await _save();
      error = null;
      _publish(_pending.isEmpty ? 'idle' : 'waiting');
      _schedule();
    } catch (failure) {
      if (_disposed || revision != _revision) return;
      if (failure is FormatException || failure is TypeError) {
        error = 'No pudimos leer los agregados o la cola. Se conservaron sin enviar.';
        _publish('invalid_data');
        return;
      }
      if (failure is ApiException) {
        error = failure.message;
        if (failure.status == 401 || api.sessions.canStartNew) {
          _publish('session_required');
          return;
        }
        if (_saved != null && _pending.isNotEmpty) {
          final op = _pending.first;
          op['attempts'] = (op['attempts'] as int) + 1;
          if ([403, 404, 409, 422].contains(failure.status)) {
            _saved!['blocked'] = failure.status;
          } else {
            final seconds = min(
              900,
              16 * pow(2, min(op['attempts'] as int, 6)).toInt(),
            );
            final delay = failure.retryAfter ?? Duration(seconds: seconds);
            final due = now()
                .add(delay < spacing ? spacing : delay)
                .millisecondsSinceEpoch;
            _saved!['next_at'] = max(_saved!['next_at'] as int, due);
          }
          try {
            await _save();
          } catch (_) {
            error =
                'No pudimos guardar el reintento. No se enviarán más métricas.';
            _publish('storage_error');
            return;
          }
        }
        _publish(_saved?['blocked'] != null ? 'conflict' : 'waiting');
        _schedule();
        return;
      }
      error = 'No pudimos guardar los pendientes. El envío está detenido.';
      _publish('storage_error');
    }
  }

  void _stage(
    UsageJson snapshot,
    int lowerBound, {
    required bool generalAvailable,
  }) {
    final windows = <Json>[];
    final sources = snapshot['windows'] as List? ?? [];
    if (sources.length > maxPending) {
      throw const FormatException('Capture retention limit exceeded');
    }
    final sourceIds = sources.map((raw) => (raw as Map)['id']).toSet();
    _seen.removeWhere((id, _) => !sourceIds.contains(id));
    for (final raw in sources) {
      final row = Map<String, dynamic>.from(raw as Map);
      if (row['id'] is! String ||
          !_uuid.hasMatch(row['id'] as String) ||
          row['window_start_ms'] is! int ||
          row['window_end_ms'] is! int ||
          row['category_taxonomy_version'] != 'categories-provisional-v1' ||
          row['mapping_version'] != 'android-app-categories-v1') {
        throw const FormatException('Unsupported capture window');
      }
      final start = row['window_start_ms'] as int;
      final end = row['window_end_ms'] as int;
      if (_seen.containsKey(row['id']) ||
          start < lowerBound ||
          end <= now().subtract(retention).millisecondsSinceEpoch) {
        continue;
      }
      if (end <= start ||
          end - start > retention.inMilliseconds ||
          end > now().millisecondsSinceEpoch ||
          row['context_known'] is! bool ||
          (row['focus_session_id'] != null &&
              !_uuid.hasMatch(row['focus_session_id'] as String))) {
        throw const FormatException('Invalid capture interval');
      }
      final context = row['capture_context'];
      if (context != null) {
        if (context != 'general_usage_v1' ||
            !generalAvailable ||
            row['focus_session_id'] != null ||
            row['context_known'] != true ||
            focus.usageWorkBoundaries.any((at) => start < at && at < end)) {
          _seen[row['id'] as String] = end;
          continue;
        }
      } else if (focus.usageCaptureOwner == null) {
        continue;
      }
      var total = 0;
      final unique = <String>{};
      for (final rawCat in row['categories'] as List) {
        final cat = rawCat as Map;
        if (!categories.contains(cat['category']) ||
            !unique.add(cat['category'] as String) ||
            cat['duration_ms'] is! int ||
            cat['opening_count'] is! int ||
            (cat['duration_ms'] as int) < 0 ||
            (cat['opening_count'] as int) < 0) {
          throw const FormatException('Invalid category aggregate');
        }
        total += cat['duration_ms'] as int;
      }
      for (final key in ['unobserved_ms', 'idle_ms', 'excluded_ms']) {
        if (row[key] is! int || (row[key] as int) < 0) {
          throw const FormatException('Invalid coverage');
        }
        total += row[key] as int;
      }
      if (total != end - start) {
        throw const FormatException('Invalid duration partition');
      }
      if (row['focus_session_id'] == focus.usageCaptureSessionId &&
          focus.usageWorkBoundaries.any((at) => start < at && at < end)) {
        // Category totals cannot be split at an unseen transition without inventing data.
        row['focus_session_id'] = null;
        row['context_known'] = false;
      }
      windows.add(row);
    }
    windows.sort(
      (a, b) =>
          (a['window_start_ms'] as int).compareTo(b['window_start_ms'] as int),
    );
    for (var i = 1; i < windows.length; i++) {
      if ((windows[i]['window_start_ms'] as int) <
          (windows[i - 1]['window_end_ms'] as int)) {
        throw const FormatException('Overlapping source windows');
      }
    }
    var group = <Json>[];
    for (final row in windows) {
      if (group.isNotEmpty &&
          (group.last['window_end_ms'] != row['window_start_ms'] ||
              group.first['focus_session_id'] != row['focus_session_id'] ||
              group.first['capture_context'] != row['capture_context'] ||
              group.first['context_known'] != row['context_known'] ||
              (group.first['unobserved_ms'] == 0) !=
                  (row['unobserved_ms'] == 0) ||
              (focus.usageCaptureSessionId == row['focus_session_id'] &&
                  focus.usageWorkBoundaries.contains(
                    row['window_start_ms'],
                  )))) {
        _freeze(group);
        group = [];
      }
      group.add(row);
      final elapsed =
          (row['window_end_ms'] as int) -
          (group.first['window_start_ms'] as int);
      final observed = <String, int>{};
      for (final window in group) {
        for (final category in window['categories'] as List) {
          final name = category['category'] as String;
          observed[name] =
              (observed[name] ?? 0) + (category['duration_ms'] as int);
        }
      }
      // BE-2 can accumulate different categories within a focus session.
      // Preserve the extra minute for incomplete single-category thresholds,
      // but do not wait for one category to reach five minutes when the total
      // observed time already reaches that duration. Never round up.
      final observedTotal = observed.values.fold<int>(0, (a, b) => a + b);
      final isGeneral = group.first['capture_context'] == 'general_usage_v1';
      final threshold = isGeneral
          ? generalGroupDuration.inMilliseconds
          : groupDuration.inMilliseconds;
      if (elapsed >= threshold &&
          (isGeneral ||
              group.first['unobserved_ms'] != 0 ||
              observed.isEmpty ||
              observedTotal >= threshold ||
              elapsed >= threshold + 60000)) {
        _freeze(group);
        group = [];
      }
    }
    if (group.isNotEmpty &&
        (group.first['capture_context'] == 'general_usage_v1' ||
            group.first['focus_session_id'] != focus.usageCaptureSessionId ||
            focus.usageCaptureWorkEnd == null ||
            focus.usageWorkBoundaries.contains(group.last['window_end_ms']))) {
      _freeze(group);
    }
    // Valid observations can still be waiting for a complete upload group.
    // Count only unqueued windows with observed activity, never idle time.
    _bufferedWindows = windows.where((row) {
      if (_seen.containsKey(row['id'])) return false;
      return (row['categories'] as List).any((raw) {
        final cat = raw as Map;
        return (cat['duration_ms'] as int) > 0 ||
            (cat['opening_count'] as int) > 0;
      });
    }).length;
  }

  void _freeze(List<Json> windows) {
    final totals = <String, List<int>>{};
    var missing = 0;
    for (final row in windows) {
      missing += row['unobserved_ms'] as int;
      for (final raw in row['categories'] as List) {
        final cat = raw as Map;
        final sum = totals.putIfAbsent(cat['category'] as String, () => [0, 0]);
        sum[0] += cat['duration_ms'] as int;
        sum[1] += cat['opening_count'] as int;
      }
    }
    final next = <Json>[];
    for (final category in totals.keys.toList()..sort()) {
      final sum = totals[category]!;
      if (sum[0] == 0 && sum[1] == 0) continue;
      final body = <String, dynamic>{
        'client_metric_id': newClientId(),
        if (windows.first['capture_context'] == 'general_usage_v1')
          'capture_context': 'general_usage_v1',
        'focus_session_id': windows.first['context_known'] == true
            ? windows.first['focus_session_id']
            : null,
        'observed_category': category,
        'category_taxonomy_version': 'categories-provisional-v1',
        'window_start': DateTime.fromMillisecondsSinceEpoch(
          windows.first['window_start_ms'] as int,
          isUtc: true,
        ).toIso8601String(),
        'window_end': DateTime.fromMillisecondsSinceEpoch(
          windows.last['window_end_ms'] as int,
          isUtc: true,
        ).toIso8601String(),
        'observed_duration_seconds': sum[0] ~/ 1000,
        'opening_count': sum[1],
        'coverage_complete': missing == 0,
      };
      if (!_validBody(body)) {
        throw const FormatException('Invalid grouped aggregate');
      }
      next.add({
        'body': body,
        'end_ms': windows.last['window_end_ms'],
        'attempts': 0,
      });
    }
    if (_pending.length + next.length > maxPending) return;
    _saved!['pending'] = [..._pending, ...next];
    for (final row in windows) {
      _seen[row['id'] as String] = row['window_end_ms'];
    }
  }

  @override
  void dispose() {
    _disposed = true;
    detach();
    super.dispose();
  }
}
