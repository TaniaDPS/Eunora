import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'local_content.dart';
import '../../features/intentions/domain/intention_catalog.dart';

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
        presentedGeneralUsage: p['presented_general_usage'] == true,
        clientEventId: p['client_event_id'] as String?,
      );
    });
  }
  final ApiClient api;
  static const onboardingConsentTypes = <String>[
    'usage_metrics_processing',
    'wellbeing_history',
    'model_training',
  ];
  static const onboardingConsentVersions = <String, String>{
    'usage_metrics_processing': generalUsageNoticeVersion,
    'wellbeing_history': 'wellbeing-v2',
    'model_training': 'consent-v1',
  };

  static const generalUsageNoticeVersion = 'usage-general-v1';
  static const focusUsageNoticeVersion = 'consent-v1';

  static bool hasGeneralUsageConsent(Json? state) =>
      state?['is_active'] == true &&
      state?['is_current'] == true &&
      state?['notice_version'] == generalUsageNoticeVersion &&
      state?['last_action'] == 'granted' &&
      DateTime.tryParse(state?['occurred_at'] as String? ?? '') != null;

  Future<bool> generalUsageAvailable() async {
    final capability = (await preferences())['general_usage_capture'];
    return capability is Map &&
        capability['supported'] == true &&
        capability['enabled'] == true;
  }

  static const preferencePath = 'profiles/me/intervention-preferences';
  String get _draftKey => 'eunora.onboarding.${api.transport.baseUrl}';

  Future<void> prepareOnboarding(Json draft) async {
    final storage = await SharedPreferences.getInstance();
    final owner = api.sessions.profileId;
    if (draft['consent_choices'] != null) {
      final attempt = draft['onboarding_attempt'];
      final bound = owner != null && draft['profile_id'] == owner;
      final staging =
          owner == null &&
          draft['profile_id'] == null &&
          attempt is String &&
          attempt == await api.sessions.localOnboardingAttempt();
      if (!bound && !staging) {
        throw const SessionRecoveryException('El perfil cambió.');
      }
    }
    final scoped = {
      ...draft,
      if (draft['guiding_intention'] != null &&
          draft['profile_id'] == null &&
          owner != null)
        'profile_id': owner,
    };
    if (!await storage.setString(_draftKey, jsonEncode(scoped))) {
      throw StateError('No pudimos guardar tus elecciones. Reintenta.');
    }
  }

  Future<Json?> pendingOnboarding() async {
    final storage = await SharedPreferences.getInstance();
    await storage.reload();
    final raw = storage.getString(_draftKey);
    if (raw == null) return null;
    final draft = jsonDecode(raw) as Json;
    if (draft['consent_choices'] != null && draft['profile_id'] == null) {
      final attempt = draft['onboarding_attempt'];
      if (attempt is! String ||
          attempt != await api.sessions.localOnboardingAttempt()) {
        return null; // Never attach a draft to an unrelated login.
      }
    }
    if (draft['consent_choices'] == null &&
        draft['guiding_intention'] == null &&
        draft['profile_id'] == null) {
      return draft; // Legacy preference-only draft.
    }
    final owner = await api.sessions.localProfileId();
    if (owner == null) return null;
    if (draft['profile_id'] != null && draft['profile_id'] != owner) {
      return null;
    }
    if (draft['profile_id'] == null) {
      draft['profile_id'] = owner;
      await prepareOnboarding(draft);
    }
    return draft;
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

  Future<List<Json>> consents({String? expectedProfileId}) async =>
      (await api.request(
        'GET',
        'privacy/consents',
        expectedProfileId: expectedProfileId,
      ) as List).cast<Json>();

  Future<Json> setConsent(
    String type,
    bool granted, {
    required String noticeVersion,
    bool presentedGeneralUsage = false,
    String? clientEventId,
  }) async {
    if (granted &&
        type == 'usage_metrics_processing' &&
        noticeVersion == generalUsageNoticeVersion &&
        !presentedGeneralUsage) {
      throw const ApiException(
        409,
        'Revisa y acepta el aviso de uso cotidiano.',
      );
    }
    // Consent changes use the durable journal so a lost response or an
    // offline revocation cannot be replayed as an old grant later.
    final operations = api.operations;
    if (operations != null && !operations.executing) {
      final id = clientEventId ?? newClientId();
      await operations.run('consent.set', {
        'type': type,
        'granted': granted,
        'notice_version': noticeVersion,
        'presented_general_usage': presentedGeneralUsage,
        'client_event_id': id,
      }, revocation: !granted);
      final states = await consents();
      return states.firstWhere((s) => s['consent_type'] == type);
    }
    var success = false;
    try {
      // Revocation must invalidate alarms before even the reconciliation GET.
      // The POST keeps its own balanced mutation inside this outer operation.
      if (!granted) await api.beforeReminderWrite?.call();
      // Consent is a privacy gate, not a regular background mutation. Apply
      // it directly so an old queued operation cannot block a new choice.
      final result = await _setConsent(
        type,
        granted,
        noticeVersion: noticeVersion,
        presentedGeneralUsage: presentedGeneralUsage,
        clientEventId: clientEventId ?? newClientId(),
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
    String? expectedProfileId,
    String? clientEventId,
    bool presentedGeneralUsage = false,
  }) async {
    // Reconcile after a lost response; never grant from a stale cached version.
    final state = (await consents(expectedProfileId: expectedProfileId))
        .singleWhere((s) => s['consent_type'] == type);
    final generalGrant =
        granted &&
        type == 'usage_metrics_processing' &&
        noticeVersion == generalUsageNoticeVersion &&
        presentedGeneralUsage;
    final historicalGrant =
        granted &&
        type == 'usage_metrics_processing' &&
        noticeVersion == focusUsageNoticeVersion &&
        state['required_notice_version'] == generalUsageNoticeVersion;
    if (granted &&
        ((!generalGrant &&
                !historicalGrant &&
                state['required_notice_version'] != noticeVersion) ||
            (type == 'wellbeing_history' &&
                noticeVersion != onboardingConsentVersions[type]))) {
      throw const ApiException(
        409,
        'El aviso cambió. Vuelve a cargar y revisa tu elección.',
      );
    }
    if (state['is_active'] == granted &&
        (granted
            ? state['is_current'] == true &&
                  (!generalGrant || state['notice_version'] == noticeVersion) &&
                  (!historicalGrant ||
                      state['notice_version'] != generalUsageNoticeVersion)
            : state['last_action'] == 'revoked')) {
      return state;
    }
    // Return the confirmed event itself. Callers can persist its identity before
    // another network request, including a failed refresh of current consents.
    return await api.request(
      'POST',
      'privacy/consent-events',
      expectedProfileId: expectedProfileId,
      body: {
        'client_event_id': ?clientEventId,
        'consent_type': type,
        'action': granted ? 'granted' : 'revoked',
        'notice_version': noticeVersion,
        // Never copy this capability from the server. It identifies the
        // wellbeing notice shipped in this app (including onboarding).
        if (granted && type == 'wellbeing_history')
          'presented_notice_version': onboardingConsentVersions[type],
        if (generalGrant) 'presented_notice_version': generalUsageNoticeVersion,
      },
    ) as Json;
  }

  /// The profile-bound draft is the recovery journal for first-use grants.
  /// Do not enqueue a stale grant in the general operation queue: it must
  /// remain possible to review or decline a changed notice at the gate.
  Future<void> finishPreparedOnboarding(Json draft) async {
    final owner = draft['profile_id'] as String?;
    final choices = draft['consent_choices'] as Json?;
    if (owner == null ||
        choices == null ||
        await api.sessions.localProfileId() != owner) {
      throw const SessionRecoveryException('El perfil cambió.');
    }
    if (draft['consents_confirmed'] != true) {
      final states = await consents(expectedProfileId: owner);
      final accepted = <String, String>{};
      for (final entry in onboardingConsentVersions.entries) {
        final choice = choices[entry.key] as Json?;
        if (choice == null || choice['granted'] != true) continue;
        final version = choice['notice_version'] as String;
        final state = states.singleWhere((s) => s['consent_type'] == entry.key);
        // A new profile still reports the historical focus-only version.
        // Only a draft explicitly bound to the expanded notice may grant it.
        final generalGrant =
            entry.key == 'usage_metrics_processing' &&
            version == generalUsageNoticeVersion &&
            state['required_notice_version'] == focusUsageNoticeVersion;
        if (version != entry.value ||
            (!generalGrant && state['required_notice_version'] != version)) {
          throw const OnboardingNoticeChanged();
        }
        if (!isServerId(choice['client_event_id'] as String? ?? '')) {
          throw StateError(
            'No pudimos recuperar el identificador de tu elección.',
          );
        }
        accepted[entry.key] = version;
      }
      // False is the server default for new profiles. No implicit grants,
      // no revocation events for permissions that were never granted.
      for (final entry in accepted.entries) {
        try {
          await _setConsent(
            entry.key,
            true,
            noticeVersion: entry.value,
            presentedGeneralUsage:
                entry.key == 'usage_metrics_processing' &&
                entry.value == generalUsageNoticeVersion,
            expectedProfileId: owner,
            clientEventId:
                (choices[entry.key] as Json)['client_event_id'] as String,
          );
        } on ApiException catch (error) {
          if (error.status == 409) throw const OnboardingNoticeChanged();
          rethrow;
        }
      }
      draft = {...draft, 'consents_confirmed': true};
      await prepareOnboarding(draft);
    }
    await api.operations?.prepareFirstUsePreferences(draft);
    await saveOnboarding(draft);
  }

  Future<void> saveOnboarding(Json draft) async {
    final expectedOwner = draft['profile_id'] as String?;
    if (expectedOwner != null &&
        await api.sessions.localProfileId() != expectedOwner) {
      throw const SessionRecoveryException('El perfil cambió.');
    }
    if (api.operations != null && !api.operations!.executing) {
      return api.operations!.run('settings.onboarding', draft);
    }
    final selection = draft['guiding_intention'] as Json?;
    if (selection != null) {
      final category = selection['category'] as String;
      if (intentionPresetTitle(
                category,
                selection['statement_key'] as String?,
              ) ==
              null ||
          !isServerId(selection['client_id'] as String? ?? '')) {
        throw StateError('No pudimos recuperar la intención elegida.');
      }
    }
    await api.request(
      'PUT',
      'profiles/me/improvement-areas',
      expectedProfileId: expectedOwner,
      body: {'improvement_areas': draft['improvement_areas']},
    );
    final frequency = draft['frequency'] as String;
    await updatePreferences({
      'max_per_24_hours': {'frequent': 4, 'balanced': 2, 'calm': 1}[frequency],
      'time_zone': draft['time_zone'],
    });
    await LocalContent(api)
        .write('settings', 'onboarding', {'frequency': frequency});
    if (selection != null) {
      await api.request(
        'POST',
        'guiding-intentions',
        expectedProfileId: expectedOwner,
        body: {
          'client_guiding_intention_id': selection['client_id'],
          'area': intentionApiAreas[selection['category']],
          'statement_kind': 'preset',
          'statement_key': selection['statement_key'],
          'suggestion_frequency': frequency,
        },
      );
    }
    if (expectedOwner != null &&
        await api.sessions.localProfileId() != expectedOwner) {
      throw const SessionRecoveryException('El perfil cambió.');
    }
    await completeOnboarding();
  }
}

class OnboardingNoticeChanged extends ApiException {
  const OnboardingNoticeChanged()
    : super(
        409,
        'El aviso de privacidad cambió. Revisa tus elecciones antes de continuar.',
      );
}
