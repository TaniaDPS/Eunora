import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/messages_interventions/domain/messages_interventions.dart';
import 'api_client.dart';
import 'local_content.dart' show isServerId;

/// One immutable, profile-scoped action per intervention until acknowledged.
class ApiInterventions {
  ApiInterventions(this.api, {DateTime Function()? now})
    : now = now ?? DateTime.now;
  final ApiClient api;
  final DateTime Function() now;
  Future<void> _tail = Future.value();
  static const actions = {
    EunoraInterventionStatus.accepted: 'accepted',
    EunoraInterventionStatus.postponed: 'postponed',
    EunoraInterventionStatus.dismissed: 'dismissed',
    EunoraInterventionStatus.rejected: 'rejected',
    EunoraInterventionStatus.intentionalUse: 'intentional_use',
  };

  EunoraInterventionStatus status(Object? value) => switch (value) {
    'pending' => EunoraInterventionStatus.pending,
    'accepted' => EunoraInterventionStatus.accepted,
    'postponed' => EunoraInterventionStatus.postponed,
    'dismissed' => EunoraInterventionStatus.dismissed,
    'rejected' => EunoraInterventionStatus.rejected,
    'intentional_use' => EunoraInterventionStatus.intentionalUse,
    _ => throw const FormatException('Unknown intervention state'),
  };

  String? _recommendedExercise(Json row) {
    final action = row['recommended_action'];
    if (action is! Map || action['kind'] != 'open_exercise') return null;
    final id = action['exercise_id'];
    return id == 'screenBreak' || id == 'breathing' ? id as String : null;
  }

  EunoraIntervention decode(
    Json row, {
    Json? feedback,
    List<Json> history = const [],
  }) => EunoraIntervention(
    id: row['id'] as String,
    title: row['message'] as String,
    status: status(row['status']),
    occurredAt: DateTime.parse(row['generated_at'] as String).toLocal(),
    durationMinutes: 0,
    reason: row['explanation'] as String,
    response: status(row['status']).label,
    result: 'Aceptar una sugerencia no registra una pausa realizada.',
    usedInformation: const [],
    postponedUntil: DateTime.tryParse(row['postponed_until'] as String? ?? ''),
    respondedAt: DateTime.tryParse(row['responded_at'] as String? ?? ''),
    reasonCode: row['reason_code'] as String?,
    strategyName: row['strategy_name'] as String,
    strategyVersion: row['strategy_version'] as String,
    recommendedExerciseId: _recommendedExercise(row),
    feedbackRating: feedback?['rating'] as String?,
    falsePositive: feedback?['false_positive'] == true,
    helped: feedback?['rating'] == 'useful',
    history: [
      for (final event in history)
        InterventionReply(
          status(event['action']),
          DateTime.parse(event['responded_at'] as String),
          DateTime.tryParse(event['postponed_until'] as String? ?? ''),
        ),
    ],
  );

  Future<String> _profile() async {
    final profile = await api.sessions.localProfileId();
    if (profile == null || api.sessions.canStartNew) {
      throw const ApiException(401, 'Recupera tu sesión antes de continuar.');
    }
    return profile;
  }

  Future<void> _sameProfile(String profile) async {
    if (await _profile() != profile) {
      throw const SessionRecoveryException(
        'El perfil cambió; conservamos la operación original.',
      );
    }
  }

  String _key(String profile, String id) {
    if (!isServerId(id)) throw const FormatException('Invalid intervention ID');
    return 'eunora.intervention-action.${api.transport.baseUrl}.$profile.$id';
  }

  Future<List<EunoraIntervention>> list({bool deliverable = false}) async {
    final profile = await _profile();
    final rows = await api.list(
      deliverable
          ? 'interventions?deliverable_only=true&delivery_channel=in_app'
          : 'interventions',
    );
    await _sameProfile(profile);
    return rows.map(decode).toList();
  }

  /// History is not delivery authority. Obtain a fresh in-app snapshot by ID.
  Future<EunoraIntervention?> deliverableDetail(String id) async {
    final profile = await _profile();
    _key(profile, id);
    final elapsed = Stopwatch()..start();
    Json row;
    try {
      row = await api.request(
        'GET',
        'interventions/$id?deliverable_only=true&delivery_channel=in_app',
        expectedProfileId: profile,
      ) as Json;
    } on ApiException catch (error) {
      await _sameProfile(profile);
      if (error.status == 404) return null;
      rethrow;
    }
    await _sameProfile(profile);
    final delivery = row['delivery'];
    if (row['id'] != id ||
        delivery is! Map ||
        delivery['contract_version'] != 'intervention-delivery-v1' ||
        delivery['channel'] != 'in_app' ||
        !['pending', 'postponed'].contains(row['status'])) {
      return null;
    }
    DateTime? parse(Object? value) =>
        value is String ? DateTime.tryParse(value)?.toUtc() : null;
    final checked = parse(delivery['checked_at']);
    final expires = parse(delivery['expires_at']);
    final due = parse(
      row[row['status'] == 'postponed' ? 'postponed_until' : 'generated_at'],
    );
    if (checked == null ||
        expires == null ||
        due == null ||
        due.isAfter(checked)) {
      return null;
    }
    final lifetime = expires.difference(checked);
    if (lifetime <= elapsed.elapsed ||
        lifetime > const Duration(seconds: 60) ||
        delivery['occurrence_key'] !=
            'intervention:$id:${due.millisecondsSinceEpoch}') {
      return null;
    }
    return decode(row);
  }

  Future<EunoraIntervention> detail(String id) async {
    final profile = await _profile();
    _key(profile, id);
    final row = await api.request(
      'GET',
      'interventions/$id',
      expectedProfileId: profile,
    ) as Json;
    final history = await api.list('interventions/$id/responses');
    final feedback = await api.request(
      'GET',
      'interventions/$id/feedback',
      expectedProfileId: profile,
    ) as Json?;
    await _sameProfile(profile);
    return decode(row, feedback: feedback, history: history);
  }

  Future<Json?> _read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    final value = jsonDecode(raw);
    if (value is! Json ||
        value['version'] != 1 ||
        value['body'] is! Json ||
        value['retry_at'] is! int ||
        !['response', 'feedback'].contains(value['kind'])) {
      throw const FormatException('Invalid pending intervention action');
    }
    final body = value['body'] as Json;
    if (value['kind'] == 'response') {
      if (!isServerId(body['client_response_id'] as String? ?? '') ||
          !actions.values.contains(body['action']) ||
          body.keys.any(
            (k) => ![
              'client_response_id',
              'action',
              'postponed_until',
            ].contains(k),
          ) ||
          (body['action'] == 'postponed' &&
              DateTime.tryParse(body['postponed_until'] as String? ?? '') ==
                  null) ||
          (body['action'] != 'postponed' && body['postponed_until'] != null)) {
        throw const FormatException('Invalid response journal');
      }
    } else if (![
          'useful',
          'not_useful',
          'incorrect',
        ].contains(body['rating']) ||
        body['false_positive'] is! bool ||
        body.length != 2) {
      throw const FormatException('Invalid feedback journal');
    }
    return value;
  }

  Future<void> _write(String key, Json operation) async {
    if (!await (await SharedPreferences.getInstance()).setString(
      key,
      jsonEncode(operation),
    )) {
      throw StateError('No pudimos guardar la respuesta. No se envió.');
    }
  }

  Future<void> _serial(Future<void> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<bool> pending(String id) async =>
      await _read(_key(await _profile(), id)) != null;

  Future<void> respond(EunoraIntervention item) => _serial(() async {
    final profile = await _profile();
    final key = _key(profile, item.id);
    if (await _read(key) != null) {
      throw const ApiException(
        409,
        'Hay una operación pendiente. Reintenta esa misma operación antes de elegir otra.',
      );
    }
    final action = actions[item.status];
    if (action == null) {
      throw const ApiException(422, 'Esta respuesta no está disponible.');
    }
    final current = decode(
      await api.request(
        'GET',
        'interventions/${item.id}',
        expectedProfileId: profile,
      ) as Json,
    );
    if (!current.canRespondAt(now())) {
      throw const ApiException(
        409,
        'La sugerencia ya fue respondida o aún está pospuesta. Actualiza su estado.',
      );
    }
    final until = item.postponedUntil;
    if (action == 'postponed' && (until == null || !until.isAfter(now()))) {
      throw const ApiException(422, 'Elige una fecha futura para posponer.');
    }
    final operation = <String, dynamic>{
      'version': 1,
      'kind': 'response',
      'retry_at': 0,
      'body': {
        'client_response_id': newClientId(),
        'action': action,
        if (action == 'postponed')
          'postponed_until': until!.toUtc().toIso8601String(),
      },
    };
    await _sameProfile(profile);
    await _write(key, operation);
    await _send(profile, item.id, key, operation);
  });

  Future<void> feedback(String id, String rating, bool falsePositive) =>
      _serial(() async {
        final profile = await _profile();
        final key = _key(profile, id);
        if (await _read(key) != null) {
          throw const ApiException(
            409,
            'Hay una operación pendiente. Reinténtala antes de guardar otra valoración.',
          );
        }
        if (!['useful', 'not_useful', 'incorrect'].contains(rating)) {
          throw const FormatException('Invalid rating');
        }
        final operation = <String, dynamic>{
          'version': 1,
          'kind': 'feedback',
          'retry_at': 0,
          'body': {'rating': rating, 'false_positive': falsePositive},
        };
        await _write(key, operation);
        await _send(profile, id, key, operation);
      });

  Future<void> retry(String id) => _serial(() async {
    final profile = await _profile();
    final key = _key(profile, id);
    final operation = await _read(key);
    if (operation != null) await _send(profile, id, key, operation);
  });

  Future<bool> canDiscardRejected(String id) async {
    final profile = await _profile();
    final op = await _read(_key(profile, id));
    if (op == null ||
        op['kind'] != 'response' ||
        ![409, 422].contains(op['rejected'])) {
      return false;
    }
    final events = await api.list('interventions/$id/responses');
    await _sameProfile(profile);
    return !events.any(
      (e) =>
          e['client_response_id'] == (op['body'] as Json)['client_response_id'],
    );
  }

  Future<void> discardRejected(String id) => _serial(() async {
    final profile = await _profile();
    final key = _key(profile, id);
    if (!await canDiscardRejected(id)) {
      throw const ApiException(
        409,
        'No se confirmó que esta respuesta fuera rechazada sin aplicarse. Conservamos el pendiente.',
      );
    }
    await _sameProfile(profile);
    if (!await (await SharedPreferences.getInstance()).remove(key)) {
      throw StateError('No pudimos descartar la respuesta local.');
    }
  });

  Future<void> _send(
    String profile,
    String id,
    String key,
    Json operation,
  ) async {
    if (now().millisecondsSinceEpoch < (operation['retry_at'] as int)) {
      throw const ApiException(
        429,
        'El servidor pidió esperar antes de reintentar.',
      );
    }
    final body = operation['body'] as Json;
    final response = operation['kind'] == 'response';
    // A later ambiguous attempt must not inherit a previous definitive rejection.
    if (operation.containsKey('rejected')) {
      operation.remove('rejected');
      await _write(key, operation);
    }
    try {
      await _sameProfile(profile);
      final result = await api.request(
        response ? 'POST' : 'PUT',
        'interventions/$id/${response ? 'responses' : 'feedback'}',
        body: body,
        expectedProfileId: profile,
      ) as Json;
      if (response) {
        if (result['id'] != id) {
          throw const FormatException('Wrong response owner');
        }
        final events = await api.list('interventions/$id/responses');
        final event = events
            .where((e) => e['client_response_id'] == body['client_response_id'])
            .firstOrNull;
        if (event == null ||
            event['intervention_id'] != id ||
            event['action'] != body['action'] ||
            DateTime.tryParse(event['postponed_until'] as String? ?? '') !=
                DateTime.tryParse(body['postponed_until'] as String? ?? '')) {
          throw const FormatException(
            'The server did not confirm this exact response',
          );
        }
      } else if (result['intervention_id'] != id ||
          result['rating'] != body['rating'] ||
          result['false_positive'] != body['false_positive']) {
        throw const FormatException('The server did not confirm this feedback');
      }
      await _sameProfile(profile);
      if (!await (await SharedPreferences.getInstance()).remove(key)) {
        throw StateError(
          'No pudimos confirmar el guardado local. Reintenta la misma operación.',
        );
      }
    } on ApiException catch (failure) {
      if (response && [409, 422].contains(failure.status)) {
        operation['rejected'] = failure.status;
        await _write(key, operation);
      }
      if (failure.status == 429 || failure.retryAfter != null) {
        operation['retry_at'] = now()
            .add(failure.retryAfter ?? const Duration(minutes: 1))
            .millisecondsSinceEpoch;
        await _write(key, operation);
      }
      rethrow;
    }
  }
}
