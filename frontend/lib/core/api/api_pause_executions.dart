import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

/// One profile-scoped execution, retained until its terminal response is verified.
class ApiPauseExecutions {
  ApiPauseExecutions(this.api, {DateTime Function()? now})
    : now = now ?? DateTime.now;
  final ApiClient api;
  final DateTime Function() now;
  Future<void> _tail = Future.value();

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<String> _profile() async {
    final profile = await api.sessions.localProfileId();
    if (profile == null || api.sessions.canStartNew) {
      throw const ApiException(401, 'Recupera tu sesión antes de continuar.');
    }
    return profile;
  }

  String _key(String profile) =>
      'eunora.pause-execution.${api.transport.baseUrl}.$profile';

  Future<Json?> _read(String profile) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(_key(profile));
    if (raw == null) return null;
    final value = jsonDecode(raw);
    if (value is! Json ||
        value['version'] != 1 ||
        value['start'] is! Json ||
        value['id'] is! String ||
        value['retry_at'] is! int) {
      throw const FormatException('Invalid pending pause');
    }
    final start = value['start'] as Json;
    final finish = value['finish'];
    if (start.keys.any(
          (key) => !const {
            'exercise_id',
            'started_at',
            'intervention_id',
            'focus_session_id',
          }.contains(key),
        ) ||
        (finish != null &&
            (finish is! Json ||
                finish.keys.any(
                  (key) => !const {
                    'client_finish_id',
                    'status',
                    'ended_at',
                    'effective_seconds',
                    'result',
                  }.contains(key),
                ) ||
                !_validResult(finish['result'])))) {
      throw const FormatException('Unexpected pending pause fields');
    }
    return value;
  }

  bool _validResult(Object? value) =>
      value == null ||
      value is Json &&
          value.length == 1 &&
          value['perceived_helpfulness'] is int &&
          (value['perceived_helpfulness'] as int) >= 1 &&
          (value['perceived_helpfulness'] as int) <= 5;

  Future<void> closeInterrupted() => _serial(() async {
    final profile = await _profile();
    final journal = await _read(profile);
    if (journal == null) return;
    if (journal['finish'] != null) {
      await _sync(profile, journal);
      return;
    }
    if (now().millisecondsSinceEpoch < (journal['retry_at'] as int)) {
      throw const ApiException(429, 'Espera un momento antes de reintentar.');
    }
    Json? existing;
    try {
      existing = await api.request(
        'GET',
        'exercise-executions/${journal['id']}',
        expectedProfileId: profile,
      ) as Json;
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
    }
    if (await _profile() != profile) {
      throw const SessionRecoveryException('El perfil cambió.');
    }
    if (existing != null) {
      _verify(existing, journal['start'] as Json, journal['id'] as String);
      if (!const {
        'active',
        'completed',
        'abandoned',
      }.contains(existing['status'])) {
        throw const FormatException('Unexpected execution status');
      }
    }
    if (existing != null && existing['status'] != 'active' ||
        existing == null && journal['rejected'] == true) {
      final prefs = await SharedPreferences.getInstance();
      if (await _profile() != profile) {
        throw const SessionRecoveryException('El perfil cambió.');
      }
      if (!await prefs.remove(_key(profile))) {
        throw const ApiException(null, 'No pudimos confirmar el cierre.');
      }
      return;
    }
    journal['finish'] = {
      'client_finish_id': newClientId(),
      'status': 'abandoned',
      'ended_at': now().toUtc().toIso8601String(),
      'effective_seconds': null,
      'result': null,
    };
    await _save(profile, journal);
    await _sync(profile, journal);
  });

  Future<void> _save(String profile, Json value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_key(profile), jsonEncode(value))) {
      throw const ApiException(null, 'No pudimos conservar la pausa.');
    }
  }

  Future<Json?> pending() async => _read(await _profile());

  Future<String> profileId() => _profile();
  Future<String> privateDraftKey() async =>
      '${_key(await _profile())}.private-draft';

  Future<void> discardRejectedStart() => _serial(() async {
    final profile = await _profile();
    final journal = await _read(profile);
    if (journal == null ||
        journal['finish'] != null ||
        journal['rejected'] != true) {
      throw const ApiException(
        409,
        'No hay un inicio rechazado que se pueda descartar.',
      );
    }
    try {
      await api.request(
        'GET',
        'exercise-executions/${journal['id']}',
        expectedProfileId: profile,
      );
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
      if (await _profile() != profile) {
        throw const SessionRecoveryException('El perfil cambió.');
      }
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.remove(_key(profile))) {
        throw StateError('Could not remove rejected start');
      }
      return;
    }
    throw const ApiException(
      409,
      'La pausa existe en el servidor; recupera su estado.',
    );
  });

  Future<Json> start(
    String exercise, {
    String? interventionId,
    String? focusSessionId,
  }) => _serial(() async {
    final profile = await _profile();
    if (await _read(profile) != null) {
      throw const ApiException(
        409,
        'Recupera la pausa pendiente antes de iniciar otra.',
      );
    }
    final journal = <String, dynamic>{
      'version': 1,
      'id': newClientId(),
      'retry_at': 0,
      'start': {
        'exercise_id': exercise,
        'started_at': now().toUtc().toIso8601String(),
        'intervention_id': interventionId,
        'focus_session_id': focusSessionId,
      },
    };
    await _save(profile, journal);
    return _sync(profile, journal);
  });

  Future<Json> finish({
    required bool completed,
    required int? effectiveSeconds,
    int? helpfulness,
  }) => _serial(() async {
    final profile = await _profile();
    final journal = await _read(profile);
    if (journal == null) {
      throw const ApiException(409, 'No hay una pausa activa.');
    }
    // Never replace an ambiguous finish with a new UUID, status or timestamp.
    if (journal['finish'] == null) {
      journal['finish'] = {
        'client_finish_id': newClientId(),
        'status': completed ? 'completed' : 'abandoned',
        'ended_at': now().toUtc().toIso8601String(),
        'effective_seconds': effectiveSeconds,
        'result': helpfulness == null
            ? null
            : {'perceived_helpfulness': helpfulness},
      };
      await _save(profile, journal);
    }
    return _sync(profile, journal);
  });

  Future<Json?> retry() => _serial(() async {
    final profile = await _profile();
    final journal = await _read(profile);
    return journal == null ? null : _sync(profile, journal);
  });

  bool _sameValue(Object? actual, Object? expected) {
    if (expected is Map && actual is Map) {
      return actual.length == expected.length &&
          expected.entries.every((e) => actual[e.key] == e.value);
    }
    if (expected is String &&
        DateTime.tryParse(expected) != null &&
        actual is String &&
        DateTime.tryParse(actual) != null) {
      return DateTime.parse(actual).isAtSameMomentAs(DateTime.parse(expected));
    }
    return actual == expected;
  }

  void _verify(Json row, Json body, String id) {
    if (row['id'] != id ||
        body.entries.any((e) => !_sameValue(row[e.key], e.value))) {
      throw const FormatException(
        'Pause acknowledgement does not match journal',
      );
    }
  }

  Future<Json> _sync(String profile, Json journal) async {
    final retryAt = journal['retry_at'] as int;
    if (now().millisecondsSinceEpoch < retryAt) {
      throw const ApiException(429, 'Espera antes de reintentar la pausa.');
    }
    final id = journal['id'] as String;
    final path = 'exercise-executions/$id';
    try {
      journal.remove('rejected');
      await _save(profile, journal);
      // PUT is an exact idempotent replay, including after a lost start response.
      var row = await api.request(
        'PUT',
        path,
        body: journal['start'] as Json,
        expectedProfileId: profile,
      ) as Json;
      _verify(row, journal['start'] as Json, id);
      if (await _profile() != profile) {
        throw const SessionRecoveryException('El perfil cambió.');
      }
      if (journal['finish'] case final Json finish) {
        row = await api.request(
          'PATCH',
          '$path/finish',
          body: finish,
          expectedProfileId: profile,
        ) as Json;
        _verify(row, finish, id);
        if (await _profile() != profile) {
          throw const SessionRecoveryException('El perfil cambió.');
        }
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.remove(_key(profile))) {
          throw const ApiException(
            null,
            'No pudimos confirmar el registro local.',
          );
        }
      } else if (row['status'] != 'active') {
        throw const ApiException(
          409,
          'La pausa terminó en otro dispositivo; revisa su historial.',
        );
      }
      return row;
    } on ApiException catch (error) {
      if (journal['finish'] == null &&
          const {400, 404, 409, 422}.contains(error.status)) {
        journal['rejected'] = true;
        await _save(profile, journal);
      }
      if (error.status == 429) {
        journal['retry_at'] = now()
            .add(error.retryAfter ?? const Duration(minutes: 1))
            .millisecondsSinceEpoch;
        await _save(profile, journal);
      }
      rethrow;
    }
  }

  Future<List<Json>> history({int offset = 0, int limit = 20}) async {
    final profile = await _profile();
    final value = await api.request(
      'GET',
      'exercise-executions?limit=$limit&offset=$offset',
      expectedProfileId: profile,
    ) as List<dynamic>;
    return value.cast<Json>();
  }

  /// Read every page, keeping the same profile for the entire history.
  Future<List<Json>> fullHistory() async {
    final profile = await _profile();
    final rows = <Json>[];
    const limit = 100;
    var offset = 0;
    while (true) {
      final page = (await api.request(
        'GET',
        'exercise-executions?limit=$limit&offset=$offset',
        expectedProfileId: profile,
      ) as List<dynamic>).cast<Json>();
      if (await _profile() != profile) {
        throw const SessionRecoveryException('El perfil cambió.');
      }
      rows.addAll(page);
      if (page.length < limit) return rows;
      offset += page.length;
    }
  }

  Future<List<Json>> catalog() async {
    final profile = await _profile();
    final rows = await api.request(
      'GET',
      'exercises',
      expectedProfileId: profile,
    ) as List<dynamic>;
    return rows.cast<Json>();
  }
}
