import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../api/api_focus_sessions.dart';
import '../api/api_settings.dart';
import '../api/local_content.dart';
import 'android_reminders.dart';
import 'reminder_plan.dart';
import 'intervention_delivery.dart';
import 'focus_system_notice.dart';

/// Reconciles this device's bounded schedule with the current API/profile.
class LocalReminders extends ChangeNotifier {
  LocalReminders(
    this.api,
    this.focus, {
    this.platform = const AndroidReminders(),
    DateTime Function()? now,
    Future<Json> Function(String, [Json?])? focusNotice,
  }) : now = now ?? DateTime.now,
       _focusNotice = focusNotice ?? FocusSystemNotice.invoke;
  final ApiClient api;
  final ApiFocusSessions focus;
  final AndroidReminders platform;
  final DateTime Function() now;
  final Future<Json> Function(String, [Json?]) _focusNotice;
  Json choices = {...reminderDefaults};
  Json status = {'permission': 'checking'};
  String? error;
  bool foreground = true;
  bool _attached = false;
  int _revision = 0;
  int _inFlightMutations = 0;
  Timer? _timer, _debounce;
  int _activeRefreshes = 0;
  bool _queuedBackgroundRefresh = false;
  DateTime? _lastBackgroundCheck;
  Future<void> _nativeTail = Future.value();

  void attach() {
    if (_attached) return;
    _attached = true;
    api.beforeReminderWrite = _beforeWrite;
    api.afterReminderWrite = _afterWrite;
    api.sessions.beforeRevoke = _beforeRevoke;
    api.sessions.afterRevoke = _afterRevoke;
    api.sessions.addListener(_sessionChanged);
    focus.addListener(_focusChanged);
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (foreground) {
        changed();
      } else {
        unawaited(backgroundTick());
      }
    });
    changed();
  }

  void detach() {
    _attached = false;
    _revision++;
    _timer?.cancel();
    _debounce?.cancel();
    _queuedBackgroundRefresh = false;
    _lastBackgroundCheck = null;
    api.beforeReminderWrite = null;
    api.afterReminderWrite = null;
    api.sessions.beforeRevoke = null;
    api.sessions.afterRevoke = null;
    api.sessions.removeListener(_sessionChanged);
    focus.removeListener(_focusChanged);
    // A confirmed native schedule must survive closing the Flutter screen/process.
  }

  @override
  void dispose() {
    detach();
    super.dispose();
  }

  Future<void> _native(Future<void> Function() action) {
    final operation = _nativeTail.then((_) => action());
    _nativeTail = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> invalidate() async {
    _revision++;
    _debounce?.cancel();
    _queuedBackgroundRefresh = false;
    _lastBackgroundCheck = null;
    await _native(platform.clear);
  }

  Future<void> _beforeWrite() async {
    _inFlightMutations++;
    await invalidate();
  }

  void _afterWrite({required bool success, required bool mutation}) {
    if (mutation && _inFlightMutations > 0) _inFlightMutations--;
    if (success) {
      changed();
    }
  }

  Future<void> _beforeRevoke() async {
    _inFlightMutations++;
    await invalidate();
  }

  void _afterRevoke() {
    if (_inFlightMutations > 0) _inFlightMutations--;
    changed();
  }

  void _sessionChanged() {
    unawaited(invalidate().catchError((Object _) {}));
    changed();
  }

  void _focusChanged() {
    if (focus.busy) {
      unawaited(invalidate().catchError((Object _) {}));
    } else {
      changed();
    }
  }

  void changed() {
    if (!_attached) return;
    if (_activeRefreshes > 0) {
      // Metric POSTs can arrive while the previous delivery GET is running.
      // Finish that fresh check rather than repeatedly invalidating it.
      _queuedBackgroundRefresh = true;
      return;
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), refresh);
  }

  void lifecycle(bool visible) {
    foreground = visible;
    if (visible) {
      _lastBackgroundCheck = null;
      changed();
    } else {
      unawaited(backgroundTick());
    }
  }

  /// Also called by the Android usage service. Do not depend on the inbox
  /// widget, and avoid overlapping or excessive network reconciliation.
  Future<void> backgroundTick() async {
    if (!_attached ||
        foreground ||
        _activeRefreshes > 0 ||
        _inFlightMutations > 0 ||
        (_debounce?.isActive ?? false)) {
      return;
    }
    final current = now();
    final previous = _lastBackgroundCheck;
    if (previous != null &&
        current.difference(previous) >= Duration.zero &&
        current.difference(previous) < const Duration(minutes: 1)) {
      return;
    }
    _lastBackgroundCheck = current;
    await refresh();
  }

  Future<void> requestPermission() async {
    final access = await platform.requestPermission();
    if (!_attached) return;
    status = access;
    notifyListeners();
    await refresh();
  }

  Future<void> saveChoices(Json value) async {
    final profile = await api.sessions.localProfileId();
    if (profile == null || api.sessions.canStartNew) {
      throw const SessionRecoveryException(
        'Recupera tu sesión antes de cambiar los avisos.',
      );
    }
    final validated = {...reminderDefaults, ...value};
    if (![0, 5, 10, 15, 30, 60].contains(validated['lead_minutes'])) {
      throw const FormatException('Invalid lead time');
    }
    await invalidate();
    final storage = await SharedPreferences.getInstance();
    if (await api.sessions.localProfileId() != profile ||
        api.sessions.canStartNew) {
      throw const SessionRecoveryException(
        'El perfil cambió. Vuelve a cargar los avisos.',
      );
    }
    if (!await storage.setString(
      'eunora.content.${api.transport.baseUrl}.$profile.reminders.settings',
      jsonEncode(validated),
    )) {
      throw StateError('No pudimos guardar los controles de este dispositivo.');
    }
    if (!_attached || await api.sessions.localProfileId() != profile) return;
    choices = validated;
    await refresh();
  }

  Future<void> refresh() async {
    if (!_attached) return;
    _activeRefreshes++;
    try {
      await _refresh();
    } finally {
      _activeRefreshes--;
      if (_activeRefreshes == 0 && _queuedBackgroundRefresh) {
        _queuedBackgroundRefresh = false;
        if (_inFlightMutations == 0) changed();
      }
    }
  }

  Future<void> _refresh() async {
    if (!_attached || _inFlightMutations > 0) return;
    _debounce?.cancel();
    final revision = ++_revision;
    try {
      final profile = await api.sessions.localProfileId();
      if (revision != _revision) return;
      if (profile == null || api.sessions.canStartNew) {
        await invalidate();
        return;
      }
      if (await api.operations?.remindersBlocked() == true) {
        await invalidate();
        return;
      }
      final access = await platform.status();
      if (revision != _revision) return;
      if (access['permission'] == 'unsupported') {
        status = access;
        notifyListeners();
        return;
      }
      final local = await LocalContent(api).read('reminders', 'settings');
      final current = now().toUtc();
      final preferences = await api.request(
        'GET',
        ApiSettings.preferencePath,
        expectedProfileId: profile,
      ) as Json;
      final configured = {...reminderDefaults, ...local};
      final owner = '${api.transport.baseUrl}#$profile';
      await _native(() async {
        if (revision != _revision ||
            _inFlightMutations > 0 ||
            await api.sessions.localProfileId() != profile) {
          return;
        }
        try {
          await _focusNotice('settings', {
            'owner': owner,
            'enabled': configured['focus'] == true,
            'zone': preferences['time_zone'] ?? 'UTC',
            'start': preferences['quiet_start'],
            'end': preferences['quiet_end'],
          });
        } catch (_) {
          // A native timer policy error must not break other reminders.
        }
      });
      if (revision != _revision) return;
      final consents = (await api.request(
        'GET',
        'privacy/consents',
        expectedProfileId: profile,
      ) as List).cast<Json>();
      final days = <Json>[];
      final interventions = <Json>[];
      final deliveryItems = <Json>[];
      final goals = <Json>[];
      final daily = (configured['daily_reminder_draft'] as Map?)
          ?.cast<String, dynamic>();
      if (preferences['notifications_enabled'] == true &&
          access['permission'] == 'granted') {
        if (daily?['goals_enabled'] == true) {
          for (var offset = 0; ; offset += 100) {
            final page = (await api.request(
              'GET',
              'goals?state=active&limit=100&offset=$offset',
              expectedProfileId: profile,
            ) as List).cast<Json>();

            goals.addAll(page);
            if (page.length < 100) break;
            if (offset >= 900) {
              throw const FormatException(
                'Goal list too large to schedule safely',
              );
            }
          }
        }

        final from = localDate(current.subtract(const Duration(days: 1)));
        final to = localDate(current.add(const Duration(days: 2)));
        for (var offset = 0; ; offset += 100) {
          final page = await api.request(
            'GET',
            'agenda/range?from=$from&to=$to&limit=100&offset=$offset',
            expectedProfileId: profile,
          ) as Json;
          final rows = (page['days'] as List).cast<Json>();
          days.addAll(rows);
          if (rows.every(
            (day) => (day['totals'] as Json).values.every(
              (n) => (n as int) <= offset + 100,
            ),
          )) {
            break;
          }
          if (offset >= 900) {
            throw const FormatException('Agenda too large to schedule safely');
          }
        }
        for (var offset = 0; ; offset += 100) {
          final page = (await api.request(
            'GET',
            'interventions?deliverable_only=true&delivery_channel=android&limit=100&offset=$offset',
            expectedProfileId: profile,
          ) as List).cast<Json>();
          interventions.addAll(page);
          if (page.length < 100) break;
          if (offset >= 900) {
            throw const FormatException('Intervention list too large');
          }
        }
      }
      if (revision != _revision ||
          _inFlightMutations > 0 ||
          await api.sessions.localProfileId() != profile ||
          api.sessions.canStartNew) {
        return;
      }
      // Recover candidates by ID, then individually revalidate. A metric POST
      // already triggers changed() through ApiClient.afterReminderWrite.
      if (kDebugMode) {
        debugPrint(
          '[EunoraInterventions] permiso=${access['permission']} '
          'avisos=${preferences['notifications_enabled']} '
          'sugerencias=${preferences['suggestions_enabled']} '
          'local=${configured['interventions']} candidatos=${interventions.length} '
          'foreground=$foreground',
        );
      }
      final seen = <String>{};
      final processing = consents
          .where((row) => row['consent_type'] == 'usage_metrics_processing')
          .firstOrNull;
      if (processing?['is_active'] == true &&
          processing?['is_current'] == true &&
          preferences['suggestions_enabled'] == true &&
          preferences['intention_deviation_enabled'] == true &&
          preferences['support_style'] != 'disabled' &&
          (preferences['max_per_24_hours'] as int) > 0 &&
          access['permission'] == 'granted' &&
          preferences['notifications_enabled'] == true &&
          (configured['interventions'] == true ||
              configured['postponed'] == true)) {
        // Read the current guiding intention before the short-lived delivery GET.
        // A missing/failed read only affects copy, never delivery authorization.
        Json? guiding;
        if (interventions.isNotEmpty) {
          try {
            guiding = await api.request(
              'GET',
              'guiding-intentions/current',
              expectedProfileId: profile,
            ) as Json;
          } catch (_) {
            // The reason-specific, non-personal fallback remains available.
          }
        }
        for (final candidate in interventions) {
          if (revision != _revision || _inFlightMutations > 0) return;
          final id = candidate['id'];
          if (id is! String || !isServerId(id) || !seen.add(id)) continue;
          final clock = await platform.invoke('deliveryClock');
          final started = clock['elapsed_ms'];
          final wall = clock['wall_ms'];
          if (started is! int || wall is! int) continue;
          try {
            final row = await api.request(
              'GET',
              'interventions/$id?deliverable_only=true&delivery_channel=android',
              expectedProfileId: profile,
            ) as Json;
            final item = interventionDeliveryItem(
              row,
              id: id,
              startedElapsedMs: started,
              startedWallMs: wall,
              guidingIntention: guiding,
            );
            if (item == null && kDebugMode) {
              debugPrint(
                '[EunoraInterventions] Autorización Android no válida',
              );
            }
            if (item != null &&
                configured[item['kind'] == 'postponed'
                        ? 'postponed'
                        : 'interventions'] ==
                    true) {
              deliveryItems.add(item);
            }
          } on ApiException catch (failure) {
            if (failure.status != 404) rethrow;
          }
        }
      }
      var authorized = <String, int>{};
      await _native(() async {
        if (revision != _revision || _inFlightMutations > 0) return;
        authorized = await platform.authorized(owner);
      });
      if (revision != _revision || _inFlightMutations > 0) return;
      final snapshot = reminderPlan(
        owner: owner,
        now: current,
        preferences: preferences,
        choices: configured,
        days: days,
        goals: goals,
        interventions: const [],
        consents: consents,
        focus: focus.nativeNoticeActive ? null : focus.reminder,
        authorized: authorized,
      );
      await _native(() async {
        if (revision != _revision || _inFlightMutations > 0) return;
        if (preferences['notifications_enabled'] == true &&
            access['permission'] == 'granted') {
          if (await api.sessions.localProfileId() != profile ||
              api.sessions.canStartNew ||
              revision != _revision ||
              _inFlightMutations > 0) {
            return;
          }
          final items = (snapshot['items'] as List).cast<Json>();
          snapshot['items'] = [...deliveryItems, ...items].take(180).toList();
          await platform.replace(snapshot);
          if (kDebugMode && deliveryItems.isNotEmpty) {
            debugPrint(
              '[EunoraInterventions] Entrega Android solicitada '
              '(${deliveryItems.length}); foreground=$foreground',
            );
          }
        } else {
          await platform.clear();
        }
      });
      if (revision != _revision || _inFlightMutations > 0) return;
      choices = configured;
      status = access;
      error = null;
      notifyListeners();
    } catch (failure) {
      if (kDebugMode) {
        final label = failure is ApiException
            ? 'HTTP ${failure.status}'
            : failure.runtimeType.toString();
        debugPrint('[EunoraInterventions] Error de entrega: $label');
      }
      if (revision != _revision) return;
      await _native(platform.clear);
      if (revision != _revision) return;
      error = 'No pudimos confirmar los avisos. Se cancelaron los pendientes; vuelve a sincronizar.';
      notifyListeners();
    }
  }
}
