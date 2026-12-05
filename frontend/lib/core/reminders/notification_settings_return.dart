import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'android_reminders.dart';

class NotificationSettingsReturn {
  static const _key = 'notification_settings_return_v1';

  static Future<void> open({
    required String baseUrl,
    required String target,
    required String? profileId,
    required AndroidReminders platform,
    Map<String, dynamic> draft = const {},
  }) async {
    final status = await platform.status();
    if (status['permission'] != 'granted') {
      await platform.openSettings();
      return;
    }

    final preferences = await SharedPreferences.getInstance();
    final encoded = jsonEncode({
      ...draft,
      'base_url': baseUrl,
      'target': target,
      'profile_id': profileId,
    });

    if (!await preferences.setString(_key, encoded)) {
      throw StateError('No se pudo preparar el regreso a Permisos.');
    }

    final visit = _NotificationSettingsVisit();
    WidgetsBinding.instance.addObserver(visit);

    try {
      await platform.openSettings();
      await visit.returned.future;
    } finally {
      WidgetsBinding.instance.removeObserver(visit);
      await preferences.reload();
      if (preferences.getString(_key) == encoded) {
        await preferences.remove(_key);
      }
    }
  }

  static Future<Map<String, dynamic>?> take() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.reload();
      final encoded = preferences.getString(_key);
      if (encoded == null) return null;

      if (!await preferences.remove(_key)) return null;

      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) return null;

      final status = await const AndroidReminders().status();
      if (status['permission'] != 'denied') return null;

      return decoded;
    } catch (_) {
      return null;
    }
  }
}

class _NotificationSettingsVisit with WidgetsBindingObserver {
  final returned = Completer<void>();
  bool _leftApp = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _leftApp = true;
    }

    if (state == AppLifecycleState.resumed &&
        _leftApp &&
        !returned.isCompleted) {
      returned.complete();
    }
  }
}
