import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/messages_interventions/domain/context_support.dart';
import 'api_client.dart';

/// Local delivery reservations, scoped to API/profile. Never an upload queue.
class ApiContextSupport extends ContextSupportRepository {
  ApiContextSupport(this.api, {DateTime Function()? now})
    : now = now ?? DateTime.now {
    api.sessions.addListener(refresh);
  }
  final ApiClient api;
  final DateTime Function() now;
  Future<void> _tail = Future.value();

  @override
  void dispose() {
    api.sessions.removeListener(refresh);
    super.dispose();
  }

  @override
  Future<ContextSupportData> load({
    required String trigger,
    String? goalId,
    String? interventionId,
  }) {
    final result = _tail.then((_) => _load(trigger, goalId, interventionId));
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<ContextSupportData> loadHome() {
    final result = _tail.then((_) => _loadHome());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<ContextSupportData> _loadHome() async {
    final profile = await api.sessions.localProfileId();
    if (profile == null || api.sessions.canStartNew) {
      throw const ApiException(401, 'Recupera tu sesión antes de continuar.');
    }
    Json? intention;
    try {
      intention = await api.request(
        'GET',
        'guiding-intentions/current',
        expectedProfileId: profile,
      ) as Json;
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
    }
    final rows = <Json>[];
    var offset = 0;
    while (true) {
      final page = (await api.request(
        'GET',
        'personal-messages?limit=100&offset=$offset',
        expectedProfileId: profile,
      ) as List).cast<Json>();
      rows.addAll(page);
      if (page.length < 100) break;
      offset += page.length;
    }
    await _sameProfile(profile);
    final candidates =
        rows
            .where(
              (row) =>
                  row['active'] == true &&
                  (row['triggers'] as List).contains('start') &&
                  (row['intention_id'] == null ||
                      row['intention_id'] == intention?['id']) &&
                  (row['content'] as String).trim().isNotEmpty,
            )
            .toList()
          ..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
    final area = intention?['area'] as String? ?? 'general';
    final storage = await SharedPreferences.getInstance();
    final key =
        'eunora.content.${api.transport.baseUrl}.$profile.home.rotation.${intention?['id'] ?? 'none'}.$area';
    await storage.reload();
    final previous = storage.getString(key);
    final defaults = [
      'Puedes retomar a tu ritmo.',
      ...(_homeDefaults[area] ?? _homeDefaults['general']!),
    ];
    final texts = [
      ...candidates.map((row) => row['content'] as String),
      ...defaults,
    ];
    final ids = [
      ...candidates.map((row) => row['id'] as String),
      ...List.generate(defaults.length, (i) => 'default:$i'),
    ];
    final index = (ids.indexOf(previous ?? '') + 1) % ids.length;
    await _sameProfile(profile);
    if (!await storage.setString(key, ids[index])) {
      throw StateError('No pudimos guardar la rotación de Inicio.');
    }
    await _sameProfile(profile);
    return ContextSupportData(
      message: texts[index],
      messageTrigger: 'start',
      messageReason: index < candidates.length
          ? 'home_personal'
          : 'home_default',
      reason: '',
      source: 'home',
      sampleSize: 0,
      observedDays: 0,
    );
  }

  static const _homeDefaults = <String, List<String>>{
    'focus_study': [
      'Una cosa a la vez también es avanzar.',
      'Vuelve a lo que elegiste, sin exigirte hacerlo perfecto.',
      'Empieza por un paso pequeño y concreto.',
    ],
    'social_media': [
      'Haz espacio para lo que quieres hacer fuera de la pantalla.',
      'Puedes elegir cuándo seguir y cuándo hacer una pausa.',
      'Tu atención también merece un descanso.',
    ],
    'rest': [
      'Puedes dejar algo para mañana.',
      'Darte un momento de calma también es cuidarte.',
      'Baja el ritmo poco a poco, sin exigirte desconectar de golpe.',
    ],
    'emotional_wellbeing': [
      'No necesitas resolver todo lo que sientes ahora.',
      'Puedes escucharte sin juzgar lo que aparece.',
      'Date el espacio que necesitas, a tu ritmo.',
    ],
    'organization_goals': [
      'Un paso pequeño también cuenta.',
      'Elige algo posible para avanzar hoy.',
      'Puedes retomar desde donde estás.',
    ],
    'general': [
      'Un paso pequeño también cuenta.',
      'Date un momento para elegir qué necesitas hoy.',
      'Puedes volver a empezar a tu ritmo.',
    ],
  };

  Future<void> _sameProfile(String profile) async {
    if (await api.sessions.localProfileId() != profile ||
        api.sessions.canStartNew) {
      throw const SessionRecoveryException(
        'El perfil cambió. Actualiza el contexto.',
      );
    }
  }

  Future<ContextSupportData> _load(
    String trigger,
    String? goal,
    String? intervention,
  ) async {
    final profile = await api.sessions.localProfileId();
    if (profile == null || api.sessions.canStartNew) {
      throw const ApiException(401, 'Recupera tu sesión antes de continuar.');
    }
    final storage = await SharedPreferences.getInstance();
    await storage.reload();
    final key =
        'eunora.content.${api.transport.baseUrl}.$profile.support.deliveries';
    final raw = storage.getString(key);
    final current = now().toUtc();
    final cutoff = current
        .subtract(const Duration(hours: 24))
        .millisecondsSinceEpoch;
    final history = [
      for (final entry in (raw == null ? <dynamic>[] : jsonDecode(raw) as List))
        if ((entry as Json)['at'] as int > cutoff) entry,
    ].cast<Json>();
    final response = await api.request(
      'POST',
      'support/context',
      expectedProfileId: profile,
      body: {
        'trigger': trigger,
        'goal_id': ?goal,
        'intervention_id': ?intervention,
        'excluded_message_ids': history.map((e) => e['id']).toSet().toList(),
      },
    ) as Json;
    await _sameProfile(profile);
    final recommendation = response['recommendation'] as Json;
    if (response['message_origin'] != 'user' ||
        recommendation['origin'] != 'rules' ||
        recommendation['version'] != 'support-rules-v1') {
      throw const FormatException('Origen del apoyo no compatible.');
    }
    var message = response['message'] as Json?;
    var messageReason = response['message_reason'] as String;
    final selectedId = message?['id'];
    if (message != null &&
        (history.length >= (response['max_messages_per_24_hours'] as int) ||
            history.any((e) => e['id'] == selectedId))) {
      message = null;
      messageReason = 'local_frequency_limit';
    }
    if (message != null) {
      if (message['active'] != true ||
          !(message['triggers'] as List).contains(
            response['message_trigger'],
          )) {
        throw const FormatException('Mensaje fuera de contexto.');
      }
      await _sameProfile(profile);
      if (!await storage.setString(
        key,
        jsonEncode([
          ...history,
          {'id': message['id'], 'at': current.millisecondsSinceEpoch},
        ]),
      )) {
        throw StateError('No pudimos guardar el límite de repetición.');
      }
      await _sameProfile(profile);
    }
    return ContextSupportData(
      message: message?['content'] as String?,
      messageTrigger: message == null
          ? null
          : response['message_trigger'] as String,
      messageReason: messageReason,
      focusMinutes: recommendation['focus_minutes'] as int?,
      breakMinutes: recommendation['break_minutes'] as int?,
      reason: recommendation['reason'] as String,
      source: recommendation['source'] as String,
      sampleSize: recommendation['sample_size'] as int,
      observedDays: recommendation['observed_days'] as int,
    );
  }
}
