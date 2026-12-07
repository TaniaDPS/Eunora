import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../api/api_focus_sessions.dart';
import '../api/api_settings.dart';
import '../api/local_content.dart';
import 'reminder_plan.dart';

class FocusSystemNotice {
  FocusSystemNotice(this.focus);
  final ApiFocusSessions focus;
  static const channel = MethodChannel('eunora/focus-notice');
  bool _attached = false;
  Timer? _poll;
  bool _reading = false;
  int _revision = 0;
  Future<void> _tail = Future.value();
  void attach() {
    if (_attached) return;
    _attached = true;
    focus.addListener(changed);
    focus.api.sessions.addListener(changed);
    focus.api.sessions.stopFocusNotice = stop;
    focus.beforeStartSync = _prepareStart;
    focus.nativeClock = _journal;
    changed();
  }

  void detach() {
    _attached = false;
    _revision++;
    focus.removeListener(changed);
    focus.api.sessions.removeListener(changed);
    focus.api.sessions.stopFocusNotice = null;
    focus.beforeStartSync = null;
    focus.nativeClock = null;
    _poll?.cancel();
  }

  Future<Json> _journal(String? action) async {
    final owner = focus.usageCaptureOwner;
    final session = focus.nativeSessionId;
    if (owner == null ||
        session == null ||
        await focus.api.sessions.localProfileId() != owner) {
      return {};
    }
    return invoke('journal', {
      'owner': '${focus.api.transport.baseUrl}#$owner',
      'session': session,
      'action': ?action,
    });
  }

  Future<void> _pollNative() async {
    if (!_attached ||
        _reading ||
        focus.busy ||
        focus.blocked ||
        !focus.startConfirmed ||
        focus.ended) {
      return;
    }
    _reading = true;
    try {
      final snapshot = await _journal(null);
      final known = focus.nativeAckIds.toSet();
      final events = (snapshot['events'] as List? ?? const []);
      if (events.any((e) => !known.contains((e as Map)['id'])) ||
          (snapshot['interrupted'] == true && !focus.interrupted)) {
        await focus.settleDeadline();
      }
    } catch (_) {
      // The durable native outbox is retained for the next reconciliation.
    } finally {
      _reading = false;
    }
  }

  void changed() {
    if (!_attached || focus.busy) return;
    final revision = ++_revision;
    _tail = _tail
        .then((_) async {
          final owner = await focus.api.sessions.localProfileId();
          if (revision != _revision || !_attached || focus.busy) return;
          // Initial attach precedes local restore. Do not erase its native outbox.
          if (!focus.exists ||
              owner == null ||
              owner != focus.usageCaptureOwner) {
            return;
          }
          if (focus.ended) {
            _poll?.cancel();
            _poll = null;
            focus.nativeNoticeActive = false;
            if (!focus.pending) {
              await invoke('sync', {'active': false, 'preserve_alert': true});
            }
            return;
          }
          if (!focus.startConfirmed) {
            if (focus.blocked) {
              await invoke('sync', {'active': false, 'preserve_alert': true});
            }
            return;
          }

          if (!focus.timingKnown) return;
          if (focus.blocked) {
            await _journal('interrupt');
            return;
          }
          final remaining =
              (focus.inRest
                  ? focus.plan.breakDuration
                  : focus.plan.focusDuration) -
              (focus.inRest ? focus.restElapsed : focus.blockElapsed);
          final deadline = focus.now().toUtc().add(remaining);
          final result = await invoke('sync', {
            'active': true,
            'owner': '${focus.api.transport.baseUrl}#$owner',
            'session': focus.nativeSessionId,
            'end': (deadline.microsecondsSinceEpoch + 999) ~/ 1000,
            'remaining': remaining.inMilliseconds.clamp(0, 10800000),
            'phase': focus.inRest ? 'rest' : 'work',
            'paused': focus.phase.startsWith('paused_'),
            'awaiting_decision': focus.awaitingNextBlockDecision,
            'interrupted': focus.interrupted,
            'focus_ms': focus.plan.focusDuration.inMilliseconds,
            'rest_ms': focus.plan.breakDuration.inMilliseconds,
            'ack': focus.nativeAckIds,
          });
          focus.nativeNoticeActive =
              result['applied'] == true || focus.nativeNoticeActive;
          focus.notificationDenied = result['notifications_allowed'] == false;
          if (result['supported'] == true) {
            _poll ??= Timer.periodic(
              const Duration(seconds: 1),
              (_) => _pollNative(),
            );
          }
        })
        .catchError((Object _) {});
  }

  Future<void> _prepareStart() {
    final revision = ++_revision;
    final prepared = _tail.then((_) async {
      final owner = await focus.api.sessions.localProfileId();
      if (!_attached || revision != _revision || owner == null) {
        throw const ApiException(
          null,
          'Vuelve a Eunora para iniciar el enfoque.',
        );
      }
      // A manually started timer has its own operational alerts, independent
      // of the optional agenda/intervention reminder schedule. Confirm policy
      // before Android starts, without making a reminder error block focus.
      try {
        final choices = {
          ...reminderDefaults,
          ...await LocalContent(focus.api).read('reminders', 'settings'),
        };
        if (choices['focus'] != true &&
            _attached &&
            revision == _revision &&
            await focus.api.sessions.localProfileId() == owner) {
          await invoke('settings', {
            'owner': '${focus.api.transport.baseUrl}#$owner',
            'enabled': false,
            'zone': 'UTC',
          });
        }
        final preferences =
            await focus.api
                    .request(
                      'GET',
                      ApiSettings.preferencePath,
                      expectedProfileId: owner,
                    )
                    .timeout(const Duration(seconds: 3))
                as Json;
        if (!_attached ||
            revision != _revision ||
            await focus.api.sessions.localProfileId() != owner) {
          throw const ApiException(null, 'El perfil cambió.');
        }
        await invoke('settings', {
          'owner': '${focus.api.transport.baseUrl}#$owner',
          'enabled': choices['focus'] == true,
          'zone': preferences['time_zone'] ?? 'UTC',
          'start': preferences['quiet_start'],
          'end': preferences['quiet_end'],
        });
      } catch (_) {
        // Keep the previously confirmed policy, never enable another owner.
      }
      if (!_attached ||
          revision != _revision ||
          await focus.api.sessions.localProfileId() != owner) {
        throw const ApiException(
          null,
          'El inicio del enfoque fue interrumpido.',
        );
      }
      final result =
          await invoke('prepare', {
            'owner': '${focus.api.transport.baseUrl}#$owner',
            'end': focus
                .now()
                .toUtc()
                .add(focus.plan.focusDuration)
                .millisecondsSinceEpoch,
            'phase': 'work',
            'paused': false,
          }).timeout(
            const Duration(seconds: 5),
            onTimeout: () => throw const ApiException(
              null,
              'No pudimos preparar el aviso de enfoque.',
            ),
          );
      if (!_attached || revision != _revision) {
        await invoke('sync', {'active': false});
        throw const ApiException(
          null,
          'El inicio del enfoque fue interrumpido.',
        );
      }
      if (result['supported'] == true && result['applied'] != true) {
        throw const ApiException(
          null,
          'Vuelve a Eunora para iniciar el enfoque.',
        );
      }
    });
    _tail = prepared.catchError((Object _) {});
    return prepared;
  }

  static Future<Json> invoke(String method, [Json? args]) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return {'supported': false};
    }
    try {
      return await channel.invokeMapMethod<String, dynamic>(method, args) ?? {};
    } on MissingPluginException {
      return {'supported': false};
    }
  }

  static Future<bool> test() async =>
      (await invoke('test'))['scheduled'] == true;

  Future<void> stop() async {
    _revision++;
    focus.nativeNoticeActive = false;
    _poll?.cancel();
    _poll = null;
    await invoke('sync', {'active': false});
  }
}
