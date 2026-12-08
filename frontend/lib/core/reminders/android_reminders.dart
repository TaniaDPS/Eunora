import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';

class AndroidReminders {
  const AndroidReminders();
  static const channel = MethodChannel('eunora/reminders');

  Future<Json> invoke(String method, [Json? arguments]) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return {'permission': 'unsupported'};
    }
    try {
      return await channel.invokeMapMethod<String, dynamic>(
            method,
            arguments,
          ) ??
          {};
    } on MissingPluginException {
      return {'permission': 'unsupported'};
    }
  }

  Future<Json> status() => invoke('status');
  Future<Map<String, int>> authorized(String owner) async {
    final result = await invoke('authorized', {'owner': owner});
    return (result['items'] as Map? ?? const {}).cast<String, int>();
  }

  Future<Json> requestPermission() => invoke('requestPermission');
  Future<void> openSettings() async {
    await invoke('openSettings');
  }

  Future<bool> testIntervention(String copyKey) async =>
      (await invoke('testIntervention', {
        'notification_copy': copyKey,
      }))['posted'] ==
      true;

  Future<void> openInterventionSettings() async {
    await invoke('openInterventionSettings');
  }

  Future<void> clear() async {
    await invoke('clear');
  }

  Future<void> forget(String owner) async {
    await invoke('forget', {'owner': owner});
  }

  Future<void> replace(Json snapshot) async {
    await invoke('replace', snapshot);
  }
}
