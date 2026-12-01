import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../reminders/android_reminders.dart';
import '../usage/android_usage_capture.dart';
import 'android_privacy.dart';

/// A secure deletion marker fences all normal traffic until remote + local completion.
class ProfilePrivacy extends ChangeNotifier {
  ProfilePrivacy(
    this.api, {
    this.platform = const AndroidPrivacy(),
    this.beforeCleanup,
    this.clearMemory,
    Future<void> Function(String)? eraseDevice,
  }) : eraseDevice = eraseDevice ?? _eraseAndroid;
  final ApiClient api;
  final AndroidPrivacy platform;
  final Future<void> Function()? beforeCleanup;
  final Future<void> Function()? clearMemory;
  final Future<void> Function(String) eraseDevice;
  bool pending = false, busy = false;
  Json? receipt;
  String? error;
  Future<void> _tail = Future.value();
  String get _receiptKey => 'eunora.privacy-receipt.${api.transport.baseUrl}';

  static Future<void> _eraseAndroid(String owner) async {
    await const AndroidReminders().forget(owner);
    await const AndroidUsageCapture().forget(owner);
    await const AndroidPrivacy().discard(owner);
  }

  Future<Json?> _saved() async {
    final raw = await api.sessions.store.read();
    return raw == null ? null : jsonDecode(raw) as Json;
  }

  Future<void> restore() async {
    final saved = await _saved();
    pending = saved?['profile_deletion'] is Json;
    final local = (await SharedPreferences.getInstance()).getString(
      _receiptKey,
    );
    receipt = local == null ? null : jsonDecode(local) as Json;
    // Durable remote confirmation permits finishing local cleanup without HTTP.
    if (pending) {
      await _serial(() async {
        if ((saved!['profile_deletion'] as Json)['phase'] ==
            'remote_completed') {
          await _finish(saved);
        } else {
          await _stop(saved);
        }
      });
    }
  }

  Future<void> _serial(Future<void> Function() action) {
    final operation = _tail.then((_) async {
      busy = true;
      error = null;
      notifyListeners();
      try {
        await action();
      } catch (_) {
        error = 'No pudimos completar o confirmar el borrado. Los envíos siguen bloqueados; conserva esta instalación y reintenta.';
      } finally {
        busy = false;
        notifyListeners();
      }
    });
    _tail = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> deleteProfile() => _serial(() async {
    final saved = await api.sessions.prepareProfileDeletion();
    pending = true;
    notifyListeners();
    await _stop(saved);
    await _requestDeletion(saved);
  });

  Future<void> retryDeletion() => _serial(() async {
    final saved = await _saved();
    if (saved?['profile_deletion'] is! Json) {
      throw StateError('No deletion pending');
    }
    await _stop(saved!);
    final marker = saved['profile_deletion'] as Json;
    if (marker['phase'] == 'remote_completed') {
      await _finish(saved);
      return;
    }
    try {
      final result = await api.transport.send(
        'GET',
        'privacy/deletion-receipt',
        deletionKey: marker['recovery_key'] as String,
      );
      await _confirmed(saved, result as Json);
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
      await _requestDeletion(saved);
    }
  });

  Future<void> _stop(Json saved) async {
    await api.operations?.stop();
    await beforeCleanup?.call();
    final profile = (saved['profile_deletion'] as Json)['profile_id'] as String;
    await eraseDevice('${api.transport.baseUrl}#$profile');
  }

  Future<void> _requestDeletion(Json saved) async {
    final marker = saved['profile_deletion'] as Json;
    try {
      final result = await api.transport.send(
        'DELETE',
        'profiles/me',
        token: saved['token'] as String,
        deletionKey: marker['recovery_key'] as String,
      );
      await _confirmed(saved, result as Json);
    } on ApiException catch (error) {
      if (error.status != 401) rethrow;
      // A previous request may have committed between lookup and this DELETE.
      final result = await api.transport.send(
        'GET',
        'privacy/deletion-receipt',
        deletionKey: marker['recovery_key'] as String,
      );
      await _confirmed(saved, result as Json);
    }
  }

  Json _receipt(Json value) {
    if (value['receipt_id'] is! String ||
        DateTime.tryParse(value['completed_at'] as String? ?? '') == null) {
      throw const FormatException('Invalid deletion receipt');
    }
    return {
      'receipt_id': value['receipt_id'],
      'completed_at': value['completed_at'],
    };
  }

  Future<void> _confirmed(Json saved, Json result) async {
    final marker = saved['profile_deletion'] as Json;
    final confirmed = {
      ...saved,
      'profile_deletion': {
        ...marker,
        'phase': 'remote_completed',
        'receipt': _receipt(result),
      },
    };
    await api.sessions.store.write(jsonEncode(confirmed));
    await _finish(confirmed);
  }

  Future<void> _finish(Json saved) async {
    final marker = saved['profile_deletion'] as Json;
    final profile = marker['profile_id'] as String;
    final current = await _saved();
    if ((current?['profile_deletion'] as Json?)?['recovery_key'] !=
        marker['recovery_key']) {
      throw const SessionRecoveryException(
        'El perfil cambió durante el borrado.',
      );
    }
    await _stop(saved);
    await clearMemory?.call();
    await api.operations?.purgeDeletedOwner(profile);
    final storage = await SharedPreferences.getInstance();
    final base = api.transport.baseUrl;
    for (final key in storage.getKeys().toList()) {
      final owned =
          key.startsWith('eunora.content.$base.$profile.') ||
          key == 'eunora.wellbeing.$base.$profile' ||
          key == 'eunora.pause-execution.$base.$profile' ||
          key == 'eunora.usage-outbox.$base.$profile' ||
          key.startsWith('eunora.intervention-action.$base.$profile.') ||
          key == 'eunora.operations.$base.$profile' ||
          key == 'eunora.operations.$base.$profile.versions' ||
          key == 'eunora.onboarding.$base';
      if (owned && !await storage.remove(key)) {
        throw StateError('Local cleanup failed');
      }
    }
    receipt = _receipt(marker['receipt'] as Json);
    if (!await storage.setString(_receiptKey, jsonEncode(receipt))) {
      throw StateError('Receipt storage failed');
    }
    await api.sessions.forgetDeletedProfile(pendingWritesAlreadyStopped: true);
    pending = false;
  }

  Future<void> continueWithoutProfile() async {
    if (pending || busy) throw StateError('Deletion must be completed first');
    if (!await (await SharedPreferences.getInstance()).remove(_receiptKey)) {
      throw StateError('Could not clear receipt');
    }
    receipt = null;
    notifyListeners();
  }

  Future<String> exportJson({bool includeLocalTexts = false}) async {
    if (pending || busy) {
      throw const SessionRecoveryException(
        'Primero resuelve el borrado pendiente.',
      );
    }
    final profile = await api.sessions.localProfileId();
    if (profile == null || api.sessions.canStartNew) {
      throw const SessionRecoveryException('Recupera tu sesión para exportar.');
    }
    final remote = await api.request(
      'GET',
      'profiles/me/export',
      expectedProfileId: profile,
    ) as Json;
    if (remote['version'] != 'eunora-profile-export-v1' ||
        remote['profile_id'] != profile) {
      throw const FormatException('Export belongs to another profile/version');
    }
    final storage = await SharedPreferences.getInstance();
    final base = api.transport.baseUrl;
    final device = <String, dynamic>{};
    final history = storage.getString('eunora.wellbeing.$base.$profile');
    if (history != null) {
      device['wellbeing_check_ins'] = [
        for (final row
            in ((jsonDecode(history) as Json)['entries'] as List).cast<Json>())
          {
            'id': row['id'],
            'recorded_at': row['recorded_at'],
            'time_zone': row['time_zone'],
            'mood': row['mood'],
            'energy': row['energy'],
            if (includeLocalTexts) 'note': row['note'],
          },
      ];
    }
    if (includeLocalTexts) {
      final labels = <String, dynamic>{};
      final prefix = 'eunora.content.$base.$profile.';
      for (final key in storage.getKeys()) {
        if (!key.startsWith(prefix)) continue;
        final kind = key.substring(prefix.length).split('.').first;
        if (!{
          'goals',
          'tasks',
          'habits',
          'agenda',
          'intentions',
          'focus_messages',
        }.contains(kind)) {
          continue;
        }
        final raw = storage.getString(key);
        if (raw != null) labels[key.substring(prefix.length)] = jsonDecode(raw);
      }
      device['local_texts'] = labels;
    }
    if (await api.sessions.localProfileId() != profile || pending) {
      throw const SessionRecoveryException(
        'El perfil cambió durante la exportación.',
      );
    }
    return const JsonEncoder.withIndent('  ').convert({
      'version': 'eunora-device-export-v1',
      'remote': remote,
      'local_texts_included': includeLocalTexts,
      'device': device,
    });
  }

  Future<bool> savePreparedExport(String content) async {
    final profile = await api.sessions.localProfileId();
    final decoded = jsonDecode(content) as Json;
    if (profile == null ||
        pending ||
        busy ||
        (decoded['remote'] as Json)['profile_id'] != profile) {
      throw const SessionRecoveryException(
        'El perfil cambió. Prepara otra copia.',
      );
    }
    return platform.saveExport(
      content,
      owner: '${api.transport.baseUrl}#$profile',
    );
  }
}
