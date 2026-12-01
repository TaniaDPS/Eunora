import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'local_content.dart';

/// Server preferences and independent, versioned consent choices.
class ApiSettings {
  ApiSettings(this.api) {
    api.operations?.register('settings.preferences', (p) async {
      await updatePreferences(p);
    });
    api.operations?.register('settings.onboarding', saveOnboarding);
    api.operations?.register('consent.set', (p) async {
      await setConsent(
        p['type'] as String,
        p['granted'] as bool,
        noticeVersion: p['notice_version'] as String,
      );
    });
  }
  final ApiClient api;
  static const preferencePath = 'profiles/me/intervention-preferences';
  String get _draftKey => 'eunora.onboarding.${api.transport.baseUrl}';

  Future<void> prepareOnboarding(Json draft) async {
    final storage = await SharedPreferences.getInstance();
    if (!await storage.setString(_draftKey, jsonEncode(draft))) {
      throw StateError('No pudimos guardar tus elecciones. Reintenta.');
    }
  }

  Future<Json?> pendingOnboarding() async {
    final storage = await SharedPreferences.getInstance();
    final raw = storage.getString(_draftKey);
    return raw == null ? null : jsonDecode(raw) as Json;
  }

  Future<void> completeOnboarding() async {
    final storage = await SharedPreferences.getInstance();
    if (!await storage.remove(_draftKey)) {
      throw StateError('No pudimos confirmar el inicio. Reintenta.');
    }
  }

  Future<Json> preferences() async =>
      await api.request('GET', preferencePath) as Json;

  Future<Json> updatePreferences(Json changes) async {
    if (api.operations != null && !api.operations!.executing) {
      await api.operations!.run('settings.preferences', changes);
      return preferences();
    }
    return await api.request('PATCH', preferencePath, body: changes) as Json;
  }

  Future<List<Json>> consents() async =>
      (await api.request('GET', 'privacy/consents') as List).cast<Json>();

  Future<Json> setConsent(
    String type,
    bool granted, {
    required String noticeVersion,
  }) async {
    var success = false;
    try {
      // Revocation must invalidate alarms before even the reconciliation GET.
      // The POST keeps its own balanced mutation inside this outer operation.
      if (!granted) await api.beforeReminderWrite?.call();
      if (api.operations != null && !api.operations!.executing) {
        await api.operations!.run('consent.set', {
          'type': type,
          'granted': granted,
          'notice_version': noticeVersion,
        }, revocation: !granted);
        success = true;
        return (await consents()).singleWhere((s) => s['consent_type'] == type);
      }
      final result = await _setConsent(
        type,
        granted,
        noticeVersion: noticeVersion,
      );
      success = true;
      return result;
    } finally {
      if (!granted) {
        api.afterReminderWrite?.call(success: success, mutation: true);
      }
    }
  }

  Future<Json> _setConsent(
    String type,
    bool granted, {
    required String noticeVersion,
  }) async {
    // Reconcile after a lost response; never grant from a stale cached version.
    final state = (await consents()).singleWhere(
      (s) => s['consent_type'] == type,
    );
    if (granted && state['required_notice_version'] != noticeVersion) {
      throw const ApiException(
        409,
        'El aviso cambió. Vuelve a cargar y revisa tu elección.',
      );
    }
    if (state['is_active'] == granted &&
        (granted
            ? state['is_current'] == true
            : state['last_action'] == 'revoked')) {
      return state;
    }
    // Return the confirmed event itself. Callers can persist its identity before
    // another network request, including a failed refresh of current consents.
    return await api.request(
      'POST',
      'privacy/consent-events',
      body: {
        'consent_type': type,
        'action': granted ? 'granted' : 'revoked',
        'notice_version': noticeVersion,
      },
    ) as Json;
  }

  Future<void> saveOnboarding(Json draft) async {
    if (api.operations != null && !api.operations!.executing) {
      return api.operations!.run('settings.onboarding', draft);
    }
    await api.request(
      'PUT',
      'profiles/me/improvement-areas',
      body: {'improvement_areas': draft['improvement_areas']},
    );
    final frequency = draft['frequency'] as String;
    await updatePreferences({
      'max_per_24_hours': {'frequent': 6, 'balanced': 4, 'calm': 1}[frequency],
      'time_zone': draft['time_zone'],
    });
    await LocalContent(api)
        .write('settings', 'onboarding', {'frequency': frequency});
    await completeOnboarding();
  }
}
