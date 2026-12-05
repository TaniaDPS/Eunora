part of 'api_client.dart';

final _operationZone = Object();

/// Product intents and their ordered HTTP checkpoints, partitioned by API/profile.
/// Specific focus/capture/pause journals remain responsible for their protocols.
class DurableOperations extends ChangeNotifier {
  DurableOperations(this.api, {DateTime Function()? now})
    : now = now ?? DateTime.now {
    api.operations = this;
    api.sessions.stopPendingWrites = stop;
    api.sessions.afterAccountLogin = (owner) => _serial(() async {
      final journal = await _read(owner);
      _stoppedOwners.remove(owner);
      journal['stopped'] = false;
      await _save(
        owner,
        journal,
      ); // Explicit login permits new writes, not cancelled replays.
    });
  }
  final ApiClient api;
  final DateTime Function() now;
  final Map<String, Future<void> Function(Json)> _handlers = {};
  Future<void> _tail = Future.value();
  Future<void> _versionsTail = Future.value();
  List<Json> entries = [];
  bool stopped = false, busy = false;
  Timer? _timer;
  final Set<String> _stoppedOwners = {};
  Future<void> rememberVersions(
    String owner,
    String method,
    String path,
    dynamic response,
  ) {
    final result = _versionsTail.then((_) async {
      if (await api.sessions.localProfileId() != owner) return;
      final storage = await SharedPreferences.getInstance();
      final key = '${_key(owner)}.versions';
      final raw = storage.getString(key);
      final versions = raw == null
          ? <String, dynamic>{}
          : jsonDecode(raw) as Json;
      final base = path.split('?').first;
      void remember(Json row, String resource) {
        if (row['updated_at'] is! String) return;
        versions.remove(resource);
        versions[resource] = row['updated_at'];
      }

      void rememberTask(Json row) =>
          remember(row, 'goals/${row['goal_id']}/tasks/${row['id']}');
      void rememberDay(Json day) {
        for (final section in ['scheduled_items', 'unscheduled_items']) {
          for (final row in ((day[section] as List?) ?? []).cast<Json>()) {
            remember(row, 'agenda/items/${row['id']}');
            if (row['task'] is Json) {
              rememberTask(row['task'] as Json);
            }
          }
        }
        for (final section in [
          'scheduled_habits',
          'unscheduled_habits',
          'flexible_habits',
        ]) {
          for (final row in ((day[section] as List?) ?? []).cast<Json>()) {
            remember(row, 'habits/${row['id']}');
          }
        }
        for (final row
            in ((day['unplanned_tasks'] as List?) ?? []).cast<Json>()) {
          rememberTask(row);
        }
      }

      if (response is Json && response['updated_at'] is String) {
        remember(
          response,
          method == 'POST'
              ? (RegExp(r'^agenda/items/[^/]+/replace$').hasMatch(base)
                    ? 'agenda/items/${response['id']}'
                    : '$base/${response['id']}')
              : base,
        );
      } else if (response is List) {
        for (final row in response.whereType<Json>()) {
          if (row['id'] is String) remember(row, '$base/${row['id']}');
        }
      }
      if (response is Json &&
          [
            'agenda/day',
            'agenda/range',
            'habits/daily-summary',
          ].contains(base)) {
        rememberDay(response);
        for (final day in ((response['days'] as List?) ?? []).cast<Json>()) {
          rememberDay(day);
        }
      }
      while (versions.length > 1000) {
        versions.remove(versions.keys.first);
      }
      if (!await storage.setString(key, jsonEncode(versions))) {
        throw const ApiException(
          null,
          'No pudimos conservar la versión del recurso.',
        );
      }
    });
    _versionsTail = result.catchError((Object _) {});
    return result;
  }

  bool get executing => api.operationOwner != null;
  Future<String> clientId(String key, Future<String> Function() create) async {
    final context = Zone.current[_operationZone];
    if (context is! _OperationExecution ||
        !context.active ||
        !identical(context.queue, this)) {
      return create();
    }
    final ids = context.entry.putIfAbsent(
      'client_ids',
      () => <String, dynamic>{},
    ) as Json;
    if (ids[key] is String) return ids[key] as String;
    final value = await create();
    ids[key] = value;
    await _save(context.owner, context.journal);
    return value;
  }

  void register(String kind, Future<void> Function(Json) handler) =>
      _handlers[kind] = handler;

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  String _key(String profile) =>
      'eunora.operations.${api.transport.baseUrl}.$profile';
  Future<String> _profile() async {
    final value = await api.sessions.localProfileId();
    if (value == null || api.sessions.canStartNew) {
      throw const SessionRecoveryException(
        'Recupera tu sesión para sincronizar pendientes.',
      );
    }
    return value;
  }

  Future<void> _sameOwner(String owner) async {
    if (await _profile() != owner) {
      throw const SessionRecoveryException(
        'El perfil cambió. Conservamos sus pendientes por separado.',
      );
    }
  }

  Future<Json> _read(String owner) async {
    final storage = await SharedPreferences.getInstance();
    await storage.reload();
    final raw = storage.getString(_key(owner));
    if (raw == null) {
      return {'version': 1, 'stopped': false, 'entries': <Json>[]};
    }
    final value = jsonDecode(raw);
    if (value is! Json ||
        value['version'] != 1 ||
        value['entries'] is! List ||
        value['stopped'] is! bool) {
      throw const FormatException('Invalid durable operation journal');
    }
    return value;
  }

  Future<void> _save(String owner, Json journal) async {
    final encoded = jsonEncode(journal);
    if (encoded.length > 2 * 1024 * 1024) {
      throw const ApiException(
        null,
        'Los pendientes ocupan demasiado espacio. Revisa la sincronización.',
      );
    }
    final storage = await SharedPreferences.getInstance();
    if (_stoppedOwners.contains(owner) && journal['stopped'] != true) {
      throw const SessionRecoveryException(
        'Los envíos de este perfil están detenidos.',
      );
    }
    if (!await storage.setString(_key(owner), encoded)) {
      throw const ApiException(null, 'No pudimos guardar la operación.');
    }
    if ((await api.sessions._read())?['profile_id'] == owner) {
      entries = (journal['entries'] as List).cast<Json>();
      stopped = journal['stopped'] == true;
      notifyListeners();
    }
  }

  static String canonical(Object? value) {
    Object? ordered(Object? v) {
      if (v is Map) {
        return {
          for (final key in v.keys.cast<String>().toList()..sort())
            key: ordered(v[key]),
        };
      }
      if (v is List) return v.map(ordered).toList();
      return v;
    }

    return jsonEncode(ordered(value));
  }

  /// First-use recovery only: seed the preference version before queuing the
  /// onboarding write, or repair the old ONB02 checkpoint that never sent it.
  /// Never replace an existing version or retry an attempted conditional write.
  Future<void> prepareFirstUsePreferences(Json draft) => _serial(() async {
    final owner = await _profile();
    if (draft['profile_id'] != owner || draft['consents_confirmed'] != true) {
      throw const SessionRecoveryException('El perfil cambió.');
    }
    final journal = await _read(owner);
    if (journal['stopped'] == true) {
      throw const SessionRecoveryException('Los envíos están detenidos.');
    }
    const path = 'profiles/me/intervention-preferences';
    final entry = (journal['entries'] as List)
        .cast<Json>()
        .where(
          (row) =>
              row['kind'] == 'settings.onboarding' &&
              !['confirmed', 'cancelled'].contains(row['state']) &&
              canonical(row['payload']) == canonical(draft),
        )
        .firstOrNull;
    if (entry != null) {
      final step = (entry['requests'] as List)
          .cast<Json>()
          .where((row) => row['method'] == 'PATCH' && row['path'] == path)
          .firstOrNull;
      final baseline = entry['baseline_versions'] as Json;
      if (entry['state'] != 'blocked' ||
          entry['http_status'] != 409 ||
          step == null ||
          step['attempted'] != false ||
          step['if_match'] != null ||
          baseline[path] != null ||
          (entry['owned_versions'] as Json?)?[path] != null) {
        return;
      }
      final current = await api._requestNetwork(
        'GET',
        path,
        expectedProfileId: owner,
      ) as Json;
      final version = current['updated_at'];
      if (version is! String) return;
      await _sameOwner(owner);
      if ((await _read(owner))['stopped'] == true) {
        throw const SessionRecoveryException('Los envíos están detenidos.');
      }
      baseline[path] = version;
      entry['state'] = 'pending';
      entry['retry_at'] = 0;
      entry.remove('http_status');
      await _save(owner, journal);
      return;
    }
    // The regular queue snapshots the version remembered by this read.
    await api._requestNetwork('GET', path, expectedProfileId: owner);
  });

  Future<void> run(
    String kind,
    Json payload, {
    bool revocation = false,
  }) => _serial(() async {
    final owner = await _profile();
    final journal = await _read(owner);
    if (journal['stopped'] == true) {
      throw const SessionRecoveryException(
        'Los envíos de este perfil están detenidos.',
      );
    }
    final rows = (journal['entries'] as List).cast<Json>();
    if (revocation) {
      for (final row in rows) {
        if (row['kind'] == 'consent.set' &&
            (row['payload'] as Json)['type'] == payload['type'] &&
            (row['payload'] as Json)['granted'] == true &&
            row['state'] != 'confirmed') {
          row['state'] = 'cancelled'; // Explicit revocation cancels previous queued grants.
        }
      }
    }
    var entry = rows
        .where(
          (e) =>
              e['kind'] == kind &&
              !['confirmed', 'cancelled'].contains(e['state']) &&
              canonical(e['payload']) == canonical(payload),
        )
        .firstOrNull;
    if (entry == null) {
      if (rows
              .where((e) => !['confirmed', 'cancelled'].contains(e['state']))
              .length >=
          100) {
        throw const ApiException(
          409,
          'Hay demasiadas operaciones pendientes. Revisa la sincronización.',
        );
      }
      entry = {
        'id': newClientId(),
        'kind': kind,
        'payload': jsonDecode(jsonEncode(payload)),
        'state': 'pending',
        'attempts': 0,
        'retry_at': 0,
        'requests': <Json>[],
        'created_at': now().toUtc().toIso8601String(),
      };
      await _versionsTail;
      final storage = await SharedPreferences.getInstance();
      final raw = storage.getString('${_key(owner)}.versions');
      entry['baseline_versions'] = raw == null
          ? <String, dynamic>{}
          : jsonDecode(raw);
      if (revocation) {
        rows.insert(0, entry);
      } else {
        rows.add(entry);
      }
      journal['entries'] = rows;
    }
    await _save(
      owner,
      journal,
    ); // Freeze the intent before any repository preflight.
    await _drain(owner, journal);
    if (entry['state'] != 'confirmed') {
      final code = entry['error_code'] as String?;
      throw ApiException(entry['http_status'] as int?, switch (code) {
        'habit_future_date' =>
          'Todavía no puedes completar un hábito de un día futuro.',
        'agenda_replacement_rejected' => 'No se pudo cambiar la tarea. Puede que ya esté planificada, completada o que la actividad haya cambiado. Actualiza la agenda e inténtalo nuevamente.',
        'habit_completion_invalid' => 'El servidor rechazó el cumplimiento del hábito. Revisa la fecha e intenta nuevamente.',
        _ => 'Operación conservada para sincronizar. Revisa los pendientes antes de repetirla.',
      }, code: code);
    }
  });

  Future<void> retryAll({String? id}) => _serial(() async {
    final owner = await _profile();
    final journal = await _read(owner);
    if (id != null) {
      for (final row in (journal['entries'] as List).cast<Json>()) {
        if (row['id'] == id && row['http_status'] != 429) {
          row['state'] = 'pending';
          row['retry_at'] = 0;
        }
      }
    }
    await _drain(owner, journal);
  });

  Future<void> reload() => _serial(() async {
    final owner = await _profile();
    final journal = await _read(owner);
    entries = (journal['entries'] as List).cast<Json>();
    stopped = journal['stopped'] == true;
    notifyListeners();
  });

  Future<void> discard(String id) => _serial(() async {
    final owner = await _profile();
    final journal = await _read(owner);
    for (final row in (journal['entries'] as List).cast<Json>()) {
      if (row['id'] == id && row['state'] != 'confirmed') {
        row['state'] = 'cancelled';
      }
    }
    await _save(
      owner,
      journal,
    ); // Explicitly cancel future sends, never claim rollback.
  });

  Future<void> stop() async {
    // The session's callback awaits durable cancellation before revocation/deletion.
    final owner = (await api.sessions._read())?['profile_id'] as String?;
    if (owner == null) return;
    _stoppedOwners.add(owner);
    final journal = await _read(owner);
    journal['stopped'] = true;
    for (final row in (journal['entries'] as List).cast<Json>()) {
      if (row['state'] != 'confirmed') row['state'] = 'cancelled';
    }
    await _save(owner, journal);
  }

  Future<void> purgeDeletedOwner(String owner) async {
    _stoppedOwners.add(owner);
    _timer?.cancel();
    await _tail;
    await _versionsTail;
    final storage = await SharedPreferences.getInstance();
    for (final key in [_key(owner), '${_key(owner)}.versions']) {
      if (!await storage.remove(key)) {
        throw StateError('No pudimos limpiar la cola eliminada.');
      }
    }
    entries = [];
    stopped = true;
    notifyListeners();
  }

  Future<bool> consentRevocationPending(String type) async {
    final owner = await api.sessions.localProfileId();
    if (owner == null) return true;
    final journal = await _read(owner);
    return journal['stopped'] == true ||
        (journal['entries'] as List).cast<Json>().any(
          (entry) =>
              entry['kind'] == 'consent.set' &&
              (entry['payload'] as Json)['type'] == type &&
              (entry['payload'] as Json)['granted'] == false &&
              !['confirmed', 'cancelled'].contains(entry['state']),
        );
  }

  Future<bool> remindersBlocked() async {
    final owner = await api.sessions.localProfileId();
    if (owner == null) return true;
    final journal = await _read(owner);
    return journal['stopped'] == true ||
        (journal['entries'] as List).cast<Json>().any(
          (entry) =>
              entry['kind'] == 'consent.set' &&
              (entry['payload'] as Json)['granted'] == false &&
              !['confirmed', 'cancelled'].contains(entry['state']),
        );
  }

  Future<void> _drain(String owner, Json journal) async {
    entries = (journal['entries'] as List).cast<Json>();
    stopped = journal['stopped'] == true;
    notifyListeners();
    if (journal['stopped'] == true) return;
    busy = true;
    notifyListeners();
    try {
      for (final entry in (journal['entries'] as List).cast<Json>()) {
        if (['confirmed', 'cancelled'].contains(entry['state'])) continue;
        if (entry['state'] == 'blocked' ||
            now().millisecondsSinceEpoch < (entry['retry_at'] as int)) {
          break;
        }
        final handler = _handlers[entry['kind']];
        if (handler == null) break;
        await _sameOwner(owner);
        if ((await _read(owner))['stopped'] == true) break;
        entry['state'] = 'sending';
        await _save(owner, journal);
        final execution = _OperationExecution(this, owner, journal, entry);
        try {
          await runZoned(
            () => handler(entry['payload'] as Json),
            zoneValues: {_operationZone: execution},
          );
          await _sameOwner(owner);
          // A concurrent stop is authoritative; never overwrite it with an old journal.
          if ((await _read(owner))['stopped'] == true) break;
          entry['state'] = 'confirmed';
          entry.remove('http_status');
          entry.remove('error_code');
        } catch (failure) {
          if ((await _read(owner))['stopped'] == true) break;
          final error = failure is ApiException
              ? failure
              : const ApiException(
                  null,
                  'No pudimos sincronizar la operación.',
                );
          final status = error.status;
          entry['http_status'] = status;
          entry.remove('error_code');
          if ([
            'habit_future_date',
            'habit_completion_invalid',
          ].contains(error.code)) {
            entry['error_code'] = error.code;
          }
          entry['attempts'] = (entry['attempts'] as int) + 1;
          final requests = (entry['requests'] as List).cast<Json>();
          if (kDebugMode &&
              (entry['kind'] == 'habit.complete' ||
                  (entry['kind'] == 'agenda.toggle' &&
                      (entry['payload'] as Json)['habit'] != null))) {
            final step = requests
                .where((r) => r['confirmed'] != true)
                .lastOrNull;
            debugPrint(
              '[Eunora] habit operation failed; HTTP=$status; '
              'code=${error.code}; method=${step?['method']}; '
              'resource=${(step?['path'] as String?)?.split('/').first}; '
              'failure=${failure.runtimeType}',
            );
          }
          // A rejected, single completion POST has not changed the server.
          // Keep its diagnostic, but do not block unrelated queued edits.
          final writes = requests.where((r) => r['method'] != 'GET').toList();
          final rejectedCompletion =
              status == 422 &&
              [
                'habit_future_date',
                'habit_completion_invalid',
              ].contains(error.code) &&
              writes.length == 1 &&
              writes.single['method'] == 'POST' &&
              RegExp(r'^habits/[^/]+/completions$')
                  .hasMatch(writes.single['path'] as String) &&
              writes.single['confirmed'] != true;
          final rejectedReplacement =
              [404, 409, 422].contains(status) &&
              writes.length == 1 &&
              writes.single['method'] == 'POST' &&
              RegExp(r'^agenda/items/[^/]+/replace$')
                  .hasMatch(writes.single['path'] as String) &&
              writes.single['confirmed'] != true;
          if (rejectedReplacement) {
            entry['error_code'] = 'agenda_replacement_rejected';
          }
          if (rejectedCompletion || rejectedReplacement) {
            entry['state'] = 'cancelled';
            await _save(owner, journal);
            continue;
          }
          entry['state'] = [403, 404, 409, 422].contains(status)
              ? 'blocked'
              : status == 401
              ? 'auth'
              : 'pending';
          final seconds = 1 << (entry['attempts'] as int).clamp(1, 8);
          entry['retry_at'] = now()
              .add(error.retryAfter ?? Duration(seconds: seconds))
              .millisecondsSinceEpoch;
          await _save(owner, journal);
          break;
        } finally {
          execution.active = false;
        }
        await _save(owner, journal);
      }
      // Retain bounded confirmations; never silently expire unconfirmed intents.
      final rows = (journal['entries'] as List).cast<Json>();
      final old = rows
          .where((e) => ['confirmed', 'cancelled'].contains(e['state']))
          .toList();
      if (old.length > 50) {
        final remove = old.take(old.length - 50).toSet();
        rows.removeWhere(remove.contains);
        journal['entries'] = rows;
        await _save(owner, journal);
      }
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void lifecycle(bool foreground) {
    _timer?.cancel();
    if (!foreground) return;
    void retry() {
      retryAll().catchError((Object _) {});
    }

    retry();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => retry());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class _OperationExecution {
  _OperationExecution(this.queue, this.owner, this.journal, this.entry);
  final DurableOperations queue;
  final String owner;
  final Json journal, entry;
  int index = 0;
  bool active = true;
  Future<dynamic> request(
    String method,
    String path,
    Json? body,
    String? expectedProfileId,
  ) async {
    await queue._sameOwner(owner);
    if (expectedProfileId != null && expectedProfileId != owner) {
      throw const SessionRecoveryException('El perfil cambió.');
    }
    if ((await queue._read(owner))['stopped'] == true) {
      throw const SessionRecoveryException('Los envíos están detenidos.');
    }
    final requests = (entry['requests'] as List).cast<Json>();
    final position = index++;
    Json step;
    if (position < requests.length) {
      step = requests[position];
      if (step['method'] != method ||
          step['path'] != path ||
          DurableOperations.canonical(step['original']) !=
              DurableOperations.canonical(body)) {
        throw const ApiException(
          409,
          'La operación cambió al recuperarla. Revisa su estado.',
        );
      }
      if (step['confirmed'] == true) {
        return jsonDecode(jsonEncode(step['response']));
      }
      if (step['read_error'] == 404) {
        throw const ApiException(
          404,
          'Resource was absent when this operation was prepared.',
        );
      }
    } else {
      if (requests.length >= 500) {
        throw const ApiException(422, 'La operación es demasiado grande.');
      }
      final frozen = body == null ? null : jsonDecode(jsonEncode(body)) as Json;
      if (method == 'POST' && path == 'personal-messages') {
        frozen?['client_message_id'] ??= newClientId();
      }
      if (method == 'POST' && path == 'privacy/consent-events') {
        frozen?['client_event_id'] ??= newClientId();
      }
      step = {
        'method': method,
        'path': path,
        'original': body,
        'body': frozen,
        'attempted': false,
      };
      requests.add(step);
      entry['requests'] = requests;
      await queue._save(owner, journal);
    }
    if (['PATCH', 'DELETE', 'PUT'].contains(method)) {
      // Completions are addressed by civil date and have no GET detail or
      // updated_at. The initial DELETE is allowed without a version; an
      // unconfirmed DELETE is still not blindly replayed below.
      final completionDelete =
          method == 'DELETE' &&
          RegExp(r'^habits/[^/]+/completions/\d{4}-\d{2}-\d{2}$')
              .hasMatch(path);
      if (!completionDelete &&
          step['if_match'] == null &&
          step['attempted'] != true) {
        final versions = entry['baseline_versions'] as Json? ?? {};
        final owned = entry['owned_versions'] as Json? ?? {};
        step['if_match'] = owned[path] ?? versions[path];
        dynamic current;
        try {
          current = await queue.api._requestNetwork(
            'GET',
            path,
            expectedProfileId: owner,
          );
        } on ApiException catch (error) {
          if (error.status != 405) rethrow;
        }
        if (current is Json && current['updated_at'] is String) {
          if (step['if_match'] == null) {
            throw const ApiException(
              409,
              'Falta la versión original. Revisa el recurso antes de editarlo.',
            );
          }
        }
      }
      if (step['attempted'] == true && step['if_match'] == null) {
        throw const ApiException(
          409,
          'No podemos repetir esta escritura sin revisar el servidor.',
        );
      }
    }
    final safePost =
        method != 'POST' ||
        ((step['body'] as Json?)?.keys.any((k) => k.startsWith('client_')) ??
            false);
    if (step['attempted'] == true && !safePost) {
      throw const ApiException(
        409,
        'La creación requiere conciliación manual.',
      );
    }
    step['attempted'] = true;
    await queue._save(owner, journal);
    dynamic result;
    try {
      result = await queue.api._requestNetwork(
        method,
        path,
        body: step['body'] as Json?,
        expectedProfileId: owner,
        ifMatch: step['if_match'] as String?,
      );
    } on ApiException catch (error) {
      if (method == 'GET' && error.status == 404) {
        step['read_error'] = 404;
        await queue._save(owner, journal);
      }
      rethrow;
    }
    await queue._sameOwner(owner);
    if ((await queue._read(owner))['stopped'] == true) {
      throw const SessionRecoveryException('Los envíos están detenidos.');
    }
    step['confirmed'] = true;
    step['response'] = result;
    if (method != 'GET' && result is Json && result['updated_at'] is String) {
      final owned = entry.putIfAbsent(
        'owned_versions',
        () => <String, dynamic>{},
      ) as Json;
      owned[method == 'POST'
              ? (RegExp(r'^agenda/items/[^/]+/replace$').hasMatch(path)
                    ? 'agenda/items/${result['id']}'
                    : '$path/${result['id']}')
              : path] =
          result['updated_at'];
    }
    await queue._save(owner, journal);
    return result;
  }
}
