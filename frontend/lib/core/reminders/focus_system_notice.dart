import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../api/api_focus_sessions.dart';

class FocusSystemNotice {
  FocusSystemNotice(this.focus);
  final ApiFocusSessions focus;
  static const channel = MethodChannel('eunora/focus-notice');
  bool _attached = false;
  int _revision = 0;
  Future<void> _tail = Future.value();
  void attach() {
    if (_attached) return;
    _attached = true;
    focus.addListener(changed);
    focus.api.sessions.addListener(changed);
    focus.api.sessions.stopFocusNotice = stop;
    focus.beforeStartSync = _prepareStart;
    changed();
  }

  void detach() {
    _attached = false;
    _revision++;
    focus.removeListener(changed);
    focus.api.sessions.removeListener(changed);
    focus.api.sessions.stopFocusNotice = null;
    focus.beforeStartSync = null;
  }

  void changed() {
    if (!_attached) return;
    final revision = ++_revision;
    _tail = _tail
        .then((_) async {
          String? owner;
          try {
            owner = await focus.api.sessions.localProfileId();
          } catch (_) {
            owner = null;
          }
          if (revision != _revision || !_attached) return;
          if (owner != null &&
              owner == focus.usageCaptureOwner &&
              focus.pending &&
              focus.busy &&
              !focus.blocked) {
            await invoke('pending', {
              'owner': '${focus.api.transport.baseUrl}#$owner',
            });
            return;
          }
          final active =
              owner != null &&
              owner == focus.usageCaptureOwner &&
              focus.startConfirmed &&
              focus.timingKnown &&
              !focus.ended &&
              !focus.pending &&
              !focus.blocked;
          final remaining = active
              ? (focus.inRest
                        ? focus.plan.breakDuration
                        : focus.plan.focusDuration) -
                    (focus.inRest ? focus.restElapsed : focus.blockElapsed)
              : Duration.zero;
          if (revision != _revision || !_attached) return;
          await invoke('sync', {
            'active': active,
            if (active) ...{
              'owner':
                  '${focus.api.transport.baseUrl}#${focus.usageCaptureOwner}',
              'end': focus.now().toUtc().add(remaining).millisecondsSinceEpoch,
              'phase': focus.inRest ? 'rest' : 'work',
              'paused': focus.phase.startsWith('paused_'),
            },
          });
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
    await invoke('sync', {'active': false});
  }
}
