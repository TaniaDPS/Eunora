import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../features/focus/controllers/focus_timer_controller.dart';
import '../../features/focus/domain/focus_preparation.dart';
import '../../features/focus/domain/focus_session_plan.dart';
import '../../features/focus/domain/focus_session_progress.dart';
import '../../features/focus/domain/focus_task_completion_store.dart';
import '../../features/goals/domain/goals_data.dart';
import '../../features/home/domain/home_dashboard.dart';
import 'api_client.dart';
import 'local_content.dart';

/// One profile-scoped focus journal. Persist before sending; replay exact bodies.
/// This is only the focus protocol, not the general application queue (P-16).
class ApiFocusSessions extends ChangeNotifier {
  ApiFocusSessions(
    this.api,
    this.local,
    this.goals,
    this.tasks, {
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final ApiClient api;
  final LocalContent local;
  final GoalsRepository goals;
  final FocusTaskCompletionStore tasks;
  final DateTime Function() now;
  Future<void> _tail = Future.value();
  Json? _saved;
  Future<void> forgetLocalState() async {
    await _tail;
    _saved = null;
    nativeNoticeActive = false;
    notificationDenied = false;
    _owner = null;
    error = null;
    blocked = false;
    notifyListeners();
  }

  String? _owner;
  String? error;
  bool blocked = false;
  bool busy = false;
  bool _restoring = false;
  Future<void> Function()? beforeStartSync;
  Future<Json> Function(String? action)? nativeClock;
  bool nativeNoticeActive = false;
  bool notificationDenied = false;
  bool get interrupted => _saved?['interrupted'] == true;
  String? get nativeSessionId => _session?['id'] as String?;
  List<String> get nativeAckIds => [
    for (final event in (_saved?['events'] as List? ?? []).cast<Json>())
      if (event['client_event_id'] is String)
        event['client_event_id'] as String,
    for (final op in (_saved?['pending'] as List? ?? []).cast<Json>())
      if (op['kind'] != 'start')
        ((op['body'] as Json)['client_event_id'] ??
                (op['body'] as Json)['client_finish_id'])
            as String,
  ];

  // Reading server state keeps confirmed work valid; writes suspend immediately.
  bool get suspendsUsageCapture => busy && !_restoring;

  bool get exists => _saved != null;
  bool get pending => _saved != null && (_saved!['pending'] as List).isNotEmpty;
  bool get ended => phase == 'ended';
  bool get inRest => phase == 'rest' || phase == 'paused_rest';
  bool get awaitingNextBlockDecision {
    if (phase != 'paused_work') return false;
    final events = _timeline;
    if (events.length < 2) return false;
    final last = events[events.length - 1];
    final previous = events[events.length - 2];
    if (last['action'] != 'pause' || previous['action'] != 'end_rest') {
      return false;
    }
    final pausedAt = DateTime.parse(last['occurred_at'] as String);
    final restEndedAt = DateTime.parse(previous['occurred_at'] as String);
    return pausedAt.difference(restEndedAt).abs() <= const Duration(seconds: 1);
  }

  // Abandonment is a historical outcome, not a route to reopen.
  bool get abandoned =>
      ended &&
      (_timeline.lastOrNull?['action'] == 'abandoned' ||
          _session?['outcome'] == 'abandoned');
  // Only used internally for offline access and journal protection.
  // Finished summaries are never recoverable in the UI.
  bool get hasPendingOrActiveJournal => exists && (pending || !ended);
  bool get timingKnown => _session?['timing_version'] == 'focus-v1';
  bool get startConfirmed => _session != null;
  String? get usageCaptureSessionId => _session?['id'] as String?;
  String? get usageCaptureOwner => _owner;
  // Confirmed transitions prevent upload groups from joining consecutive blocks.
  Set<int> get usageWorkBoundaries => {
    for (final event in (_saved?['events'] as List? ?? []).cast<Json>())
      DateTime.parse(event['occurred_at'] as String).millisecondsSinceEpoch,
  };
  DateTime? get usageCaptureWorkEnd {
    if (suspendsUsageCapture ||
        pending ||
        blocked ||
        !startConfirmed ||
        !timingKnown ||
        phase != 'work') {
      return null;
    }
    final remaining = plan.focusDuration - blockElapsed;
    return remaining > Duration.zero ? now().toUtc().add(remaining) : null;
  }

  bool get canDiscardStart =>
      !startConfirmed &&
      pending &&
      _saved!['start_absent'] == true &&
      _definitiveRejection(_saved!['start_rejection_status'] as int?);

  bool _definitiveRejection(int? status) =>
      status != null &&
      status >= 400 &&
      status < 500 &&
      ![401, 408, 425, 429].contains(status);
  Json? get _session => _saved?['session'] as Json?;
  String? get activeServerId =>
      phase == 'ended' ? null : _session?['id'] as String?;
  String get phase {
    if (_saved == null) return 'ended';
    final events = _timeline;
    return events.isEmpty
        ? (_session?['phase'] as String? ?? 'pending')
        : events.last['phase_after'] as String;
  }

  List<Json> get _timeline => [
    ...(_saved?['events'] as List? ?? []).cast<Json>(),
    for (final op in (_saved?['pending'] as List? ?? []).cast<Json>())
      if (op['kind'] != 'start')
        {
          'occurred_at':
              (op['body'] as Json)['occurred_at'] ??
              (op['body'] as Json)['ended_at'],
          'phase_after': op['phase_after'],
          'action':
              (op['body'] as Json)['action'] ?? (op['body'] as Json)['outcome'],
        },
  ];

  Duration _elapsed(String countingPhase, {bool lastBlock = false}) {
    final events = _timeline;
    var total = Duration.zero;
    for (var i = 0; i < events.length; i++) {
      if (lastBlock && events[i]['action'] == 'start_rest') {
        total = Duration.zero;
      }
      if (events[i]['phase_after'] != countingPhase) continue;
      final start = DateTime.parse(events[i]['occurred_at'] as String);
      final end = i + 1 < events.length
          ? DateTime.parse(events[i + 1]['occurred_at'] as String)
          : now().toUtc();
      if (end.isAfter(start)) total += end.difference(start);
    }
    return total;
  }

  Duration get workElapsed => _elapsed('work');
  Duration get blockElapsed =>
      workElapsed -
      Duration(microseconds: _saved?['block_start_us'] as int? ?? 0);
  Duration get restElapsed => _elapsed('rest', lastBlock: true);
  Duration get totalRestElapsed => _elapsed('rest');
  int get completedBlocks => _saved?['completed_blocks'] as int? ?? 0;

  Json? get reminder {
    if (busy ||
        pending ||
        blocked ||
        !startConfirmed ||
        !timingKnown ||
        !['work', 'rest'].contains(phase)) {
      return null;
    }
    final rest = phase == 'rest';
    final remaining =
        (rest ? plan.breakDuration : plan.focusDuration) -
        (rest ? restElapsed : blockElapsed);
    return {
      'key': 'focus:$activeServerId:$completedBlocks:$phase',
      'kind': rest ? 'rest' : 'focus',
      'at_ms': now().toUtc().add(remaining).millisecondsSinceEpoch,
    };
  }

  LocalFocusStatus clockStatus({bool rest = false}) {
    if (ended) return LocalFocusStatus.finished;
    if (!rest && inRest) return LocalFocusStatus.paused;
    final elapsed = rest ? restElapsed : blockElapsed;
    final duration = rest ? plan.breakDuration : plan.focusDuration;
    if (timingKnown && elapsed >= duration) return LocalFocusStatus.timeUp;
    if (phase == (rest ? 'rest' : 'work')) return LocalFocusStatus.running;
    return LocalFocusStatus.paused;
  }

  FocusSessionPlan get plan => decodePlan(_saved!['plan'] as Json);

  FocusSessionProgress progress() {
    final value = plan;
    for (final step in value.steps) {
      tasks.setCompleted(
        value.preparation.activity?.taskCompletionKey ?? '',
        step.id,
        (_saved!['completed_steps'] as List? ?? []).contains(step.id),
      );
    }
    return FocusSessionProgress(value, taskCompletionStore: tasks)
      ..restoreDuration(
        workElapsed,
        completedBlocks,
        known: timingKnown,
        rest: totalRestElapsed,
      );
  }

  Future<void> _serial(
    Future<void> Function() operation, {
    bool restoring = false,
  }) {
    final result = _tail.then((_) async {
      _restoring = restoring;
      busy = true;
      notifyListeners();
      try {
        final profile = await api.sessions.localProfileId();
        if (profile == null) await api.sessions.connect();
        final current = profile ?? api.sessions.profileId;
        if (_owner != null && _owner != current) {
          if (restoring) {
            _saved = null;
          } else {
            throw const ApiException(
              401,
              'La sesión de foco pertenece a otro perfil.',
            );
          }
        }
        _owner = current;
        await operation();
      } finally {
        busy = false;
        _restoring = false;
        notifyListeners();
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _save(Json value) async {
    value = {...value, 'version': 1};
    await local.write('focus', 'session', value);
    _saved = value;
    notifyListeners();
  }

  Future<void> restore() => _serial(() async {
    final saved = await local.read('focus', 'session');
    if (saved.isNotEmpty &&
        (saved['version'] != 1 ||
            saved['plan'] is! Json ||
            saved['events'] is! List ||
            saved['pending'] is! List)) {
      blocked = true;
      throw const ApiException(
        409,
        'No pudimos leer el foco guardado. Se conservó sin reemplazarlo.',
      );
    }
    _saved = saved.isEmpty ? null : saved;
    try {
      await _importNative();
      if (pending &&
          !startConfirmed &&
          _definitiveRejection(_saved!['start_rejection_status'] as int?)) {
        await _reconcileStart();
      } else if (pending) {
        await _sync();
      }
      if (pending) return;
      Json? row;
      if (_session != null && !ended) {
        row = await api.request(
          'GET',
          'focus-sessions/${_session!['id']}',
        ) as Json;
      } else {
        try {
          row = await api.request('GET', 'focus-sessions/active') as Json;
        } on ApiException catch (e) {
          if (e.status != 404) rethrow;
        }
      }
      if (row != null) {
        final events = await api.list('focus-sessions/${row['id']}/events');
        if (_session?['id'] != row['id']) {
          _saved = null;
        }
        final savedPlan = _saved?['plan'] as Json?;
        await _save({
          ...?_saved,
          'completed_steps': _saved?['completed_steps'] ?? <String>[],
          'session': row,
          'plan':
              _saved?['plan'] ??
              encodePlan(
                FocusSessionPlan(
                  preparation: FocusPreparation(
                    activity: null,
                    steps: const [],
                    suggestedFocusMinutes: 30,
                    suggestedBreakMinutes: 0,
                  ),
                  focusMinutes: ((row['planned_duration_seconds'] as int) / 60)
                      .ceil()
                      .clamp(1, 180),
                  breakMinutes: 0,
                  quietNotificationsRequested: false,
                ),
              ),
          'events': events,
          'pending': <Json>[],
          if (savedPlan != null)
            ..._confirmedBlockState(events, decodePlan(savedPlan)),
        });
        await _refreshTaskState();
      }
      error = null;
      blocked = false;
    } on ApiException catch (e) {
      _setError(e);
      if (!exists) rethrow;
    }
    if (!blocked && exists && !ended) await _settleDeadline();
  }, restoring: true);

  Future<void> _refreshTaskState() async {
    final goalId = plan.preparation.goalId;
    if (goalId == null) return;
    final goal = await goals.loadGoal(goalId);
    if (goal == null) return;
    final completed = goal.steps
        .where((s) => s.completed)
        .map((s) => s.id)
        .toSet();
    await _save({
      ..._saved!,
      'completed_steps': [
        for (final step in plan.steps)
          if (completed.contains(step.id)) step.id,
      ],
    });
    for (final step in plan.steps) {
      tasks.setCompleted(
        plan.preparation.activity?.taskCompletionKey ?? '',
        step.id,
        completed.contains(step.id),
      );
    }
  }

  /// Explicit new focus: settle the previous cycle, close any unfinished
  /// cycle as abandoned, and persist its history before allocating a new ID.
  /// Keep all pending operations if the server cannot confirm them.
  Future<void> startFresh(FocusSessionPlan value) async {
    await restore();
    if (blocked || pending) {
      throw const ApiException(
        409,
        'No pudimos comprobar tu sesión anterior. Reintenta antes de comenzar.',
      );
    }
    await start(value, replaceFinished: true, closePrevious: true);
    if (!startConfirmed || blocked || pending) {
      throw ApiException(
        409,
        error ?? 'No pudimos iniciar el enfoque. Vuelve a intentarlo.',
      );
    }
  }

  Future<void> start(
    FocusSessionPlan value, {
    bool replaceFinished = false,
    bool closePrevious = false,
  }) => _serial(() async {
    if (exists &&
        pending &&
        !blocked &&
        (closePrevious || (replaceFinished && ended))) {
      await _sync();
    }
    if (closePrevious && exists && !ended && !pending && !blocked) {
      // Import any native deadline or pause before closing the old cycle.
      // A cycle waiting for the next block decision has completed its work/rest.
      await _settleDeadline();
      if (!ended && !blocked && !pending) {
        await _finishCurrent(abandoned: !awaitingNextBlockDecision);
      }
    }
    if (blocked || pending || (exists && !ended)) {
      throw const ApiException(
        409,
        'No pudimos cerrar y sincronizar la sesión anterior. Sus datos se conservan. Revisa la conexión y reintenta.',
      );
    }
    nativeNoticeActive = false;
    notificationDenied = false;
    final body = <String, dynamic>{
      'client_focus_id': newClientId(),
      'category': switch (value.preparation.activity?.category) {
        AgendaCategory.study => 'study',
        AgendaCategory.wellbeing => 'wellbeing',
        _ => 'other',
      },
      'category_taxonomy_version': 'categories-provisional-v1',
      'planned_duration_seconds': value.focusDuration.inSeconds,
      if (value.activityId != null && value.preparation.activity!.isAgendaItem)
        'agenda_item_id': value.activityId,
      if (value.preparation.activity?.taskId != null)
        'goal_task_id': value.preparation.activity!.taskId,
    };
    await _save({
      'plan': encodePlan(value),
      'events': <Json>[],
      'completed_steps': [
        for (final step in value.steps)
          if (tasks.isCompleted(
            value.preparation.activity?.taskCompletionKey ?? '',
            step.id,
          ))
            step.id,
      ],
      'pending': [
        {'kind': 'start', 'body': body},
      ],
    });
    await _sync();
  });

  void _setError(ApiException e) {
    blocked = e.status != null && e.status! < 500 && e.status != 429;
    error = blocked
        ? '${e.message} Conservamos la operación; revisa la sesión antes de continuar.'
        : 'Pendiente de sincronizar. Tu sesión se conserva en este dispositivo.';
  }

  Future<void> _sync() async {
    try {
      while (pending) {
        final op = (_saved!['pending'] as List).first as Json;
        final kind = op['kind'];
        final id = _session?['id'];
        if (kind == 'start') {
          await _save({
            ..._saved!,
            'start_rejection_status': null,
            'start_absent': false,
          });
          await beforeStartSync?.call();
        }
        final Json row;
        try {
          row = await api.request(
            kind == 'finish' ? 'PATCH' : 'POST',
            kind == 'start'
                ? 'focus-sessions'
                : 'focus-sessions/$id/${kind == 'finish' ? 'finish' : 'events'}',
            body: op['body'] as Json,
          ) as Json;
        } on ApiException catch (e) {
          if (kind == 'start') {
            await _save({
              ..._saved!,
              'start_absent': false,
              'start_rejection_status': _definitiveRejection(e.status)
                  ? e.status
                  : null,
            });
          }
          rethrow;
        }
        final next = <String, dynamic>{
          ..._saved!,
          'pending': [..._saved!['pending'] as List]..removeAt(0),
        };
        if (kind == 'start') {
          next['session'] = row;
          next['events'] = await api.list('focus-sessions/${row['id']}/events');
        } else if (kind == 'event') {
          next['events'] = [..._saved!['events'] as List, row];
        } else {
          next['session'] = row;
          next['events'] = await api.list('focus-sessions/$id/events');
        }
        await _save(next);
      }
      error = null;
      blocked = false;
    } on ApiException catch (e) {
      _setError(e);
    }
  }

  Future<void> retry() => restore();

  Future<void> _reconcileStart() async {
    final op = (_saved!['pending'] as List).first as Json;
    if (op['kind'] != 'start') return;
    final body = op['body'] as Json;
    final key = body['client_focus_id'] as String;
    // Absence must be freshly confirmed; an earlier lookup is not permission
    // to discard after a network failure or an ambiguous subsequent POST.
    await _save({..._saved!, 'start_absent': false});
    final matches = await api.list(
      'focus-sessions?client_focus_id=${Uri.encodeQueryComponent(key)}',
    );
    Json? row;
    if (matches.isNotEmpty) {
      if (matches.length != 1 || matches.single['client_focus_id'] != key) {
        throw const ApiException(
          502,
          'El servidor no confirmó la clave del inicio.',
        );
      }
      row = matches.single;
    } else {
      try {
        final active =
            await api.request('GET', 'focus-sessions/active') as Json;
        if (active['client_focus_id'] == key) row = active;
      } on ApiException catch (e) {
        if (e.status != 404) rethrow;
      }
    }
    if (row != null) {
      for (final field in [
        'category',
        'category_taxonomy_version',
        'planned_duration_seconds',
        'intention_id',
        'goal_task_id',
        'agenda_item_id',
      ]) {
        if (row[field] != body[field]) {
          throw const ApiException(
            409,
            'La clave del inicio corresponde a otro contenido.',
          );
        }
      }
      final events = await api.list('focus-sessions/${row['id']}/events');
      await _save({
        ..._saved!,
        'session': row,
        'events': events,
        'pending': [..._saved!['pending'] as List]..removeAt(0),
        ..._confirmedBlockState(events, plan),
        'start_rejection_status': null,
      });
      blocked = false;
      error = null;
      return;
    }
    final rejected = _definitiveRejection(
      _saved!['start_rejection_status'] as int?,
    );
    await _save({..._saved!, 'start_absent': rejected});
    blocked = rejected;
    error = rejected
        ? 'El inicio fue rechazado y no existe una sesión con su clave. Puedes descartarlo explícitamente.'
        : 'El inicio sigue sin confirmar. Conservamos la operación para reintentar.';
  }

  Future<void> discardRejectedStart() => _serial(() async {
    if (startConfirmed || !pending) return;
    try {
      await _reconcileStart();
      if (startConfirmed) return;
      if (!canDiscardStart) {
        throw const ApiException(
          409,
          'No se confirmó un rechazo definitivo. Conservamos el inicio.',
        );
      }
      await local.write('focus', 'session', {});
      _saved = null;
      error = null;
      blocked = false;
    } on ApiException catch (e) {
      _setError(e);
      rethrow;
    }
  });

  Json _confirmedBlockState(List<Json> events, FocusSessionPlan configuration) {
    var work = Duration.zero;
    var baseline = Duration.zero;
    var blocks = 0;
    var done = false;
    for (var i = 0; i < events.length; i++) {
      final action = events[i]['action'];
      if (action == 'end_rest' ||
          (action == 'resume' && events[i]['phase_after'] == 'work' && done)) {
        baseline = work;
        done = false;
      }
      if ((action == 'start_rest' &&
              !done &&
              work - baseline >=
                  configuration.focusDuration -
                      const Duration(milliseconds: 1)) ||
          (action == 'pause' &&
              events[i]['phase_after'] == 'paused_work' &&
              !done &&
              work - baseline >=
                  configuration.focusDuration -
                      const Duration(milliseconds: 1)) ||
          ((action == 'completed' || action == 'abandoned') &&
              !done &&
              work - baseline >=
                  configuration.focusDuration -
                      const Duration(milliseconds: 1))) {
        blocks++;
        done = true;
      }
      if (events[i]['phase_after'] == 'work') {
        final end = i + 1 < events.length
            ? DateTime.parse(events[i + 1]['occurred_at'] as String)
            : now().toUtc();
        final start = DateTime.parse(events[i]['occurred_at'] as String);
        if (end.isAfter(start)) work += end.difference(start);
      }
    }
    return {
      'block_start_us': baseline.inMicroseconds,
      'completed_blocks': blocks,
      'block_done': done,
    };
  }

  /// Fetch first; discard unconfirmed focus operations only on explicit request.
  Future<void> recoverServerState() => _serial(() async {
    if (_session == null && pending) {
      try {
        await _reconcileStart();
      } on ApiException catch (e) {
        _setError(e);
        rethrow;
      }
      return;
    }
    if (!blocked || _session == null) return;
    final row =
        await api.request('GET', 'focus-sessions/${_session!['id']}') as Json;
    final events = await api.list('focus-sessions/${row['id']}/events');
    await _save({
      ..._saved!,
      'session': row,
      'events': events,
      'pending': <Json>[],
      ..._confirmedBlockState(events, plan),
    });
    await nativeClock?.call('reset');
    blocked = false;
    error = null;
  });

  DateTime _instant() {
    final time = now().toUtc();
    if (_timeline.isEmpty) return time;
    final last = DateTime.parse(_timeline.last['occurred_at'] as String);
    if (time.isBefore(last)) {
      throw const ApiException(
        409,
        'El reloj retrocedió. Corrige la hora y reintenta.',
      );
    }
    return time;
  }

  Future<void> _event(
    String action, {
    DateTime? at,
    Json? changes,
    String? id,
  }) async {
    if (blocked || _session == null || ended) {
      throw const ApiException(409, 'Sincroniza la sesión antes de continuar.');
    }
    final nextPhase = switch ((phase, action)) {
      ('work', 'pause') => 'paused_work',
      ('rest', 'pause') => 'paused_rest',
      ('paused_work', 'resume') => 'work',
      ('paused_rest', 'resume') => 'rest',
      ('work', 'start_rest') => 'rest',
      ('rest', 'end_rest') => 'work',
      _ => throw const ApiException(
        409,
        'Esta acción no corresponde al estado actual.',
      ),
    };
    await _save({
      ..._saved!,
      ...?changes,
      'pending': [
        ..._saved!['pending'] as List,
        {
          'kind': 'event',
          'phase_after': nextPhase,
          'body': {
            'client_event_id': id ?? newClientId(),
            'action': action,
            'occurred_at': (at ?? _instant()).toUtc().toIso8601String(),
          },
        },
      ],
    });
  }

  /// Import the native outbox before touching the journal. UUIDs survive
  /// process death and ambiguous API responses; never acknowledge unsaved data.
  Future<bool> _importNative([String? action]) async {
    if (!startConfirmed || nativeClock == null || !timingKnown || blocked) {
      return false;
    }
    final snapshot = await nativeClock!(action);
    final known = nativeAckIds.toSet();
    for (final raw in (snapshot['events'] as List? ?? const [])) {
      final entry = Map<String, dynamic>.from(raw as Map);
      final id = entry['id'] as String;
      if (!known.add(id)) continue;
      if (ended) break;
      final action = entry['action'] as String;
      final at = DateTime.fromMillisecondsSinceEpoch(
        entry['at'] as int,
        isUtc: true,
      );
      if (action == 'completed' || action == 'abandoned') {
        await _queueFinish(action == 'abandoned', at, id);
      } else {
        await _clockEvent(action, at, id: id);
      }
    }
    if (snapshot['interrupted'] == true && !interrupted) {
      await _save({..._saved!, 'interrupted': true});
    }
    return snapshot['running'] == true;
  }

  Duration _workAt(DateTime at) {
    final events = _timeline;
    var total = Duration.zero;
    for (var i = 0; i < events.length; i++) {
      if (events[i]['phase_after'] != 'work') continue;
      final start = DateTime.parse(events[i]['occurred_at'] as String);
      final next = i + 1 < events.length
          ? DateTime.parse(events[i + 1]['occurred_at'] as String)
          : at;
      final end = next.isBefore(at) ? next : at;
      if (end.isAfter(start)) total += end.difference(start);
    }
    return total;
  }

  Future<void> _clockEvent(String action, DateTime at, {String? id}) async {
    final work = _workAt(at);
    final full =
        work - Duration(microseconds: _saved?['block_start_us'] as int? ?? 0) >=
        plan.focusDuration - const Duration(milliseconds: 1);
    final done = _saved?['block_done'] == true;
    await _event(
      action,
      at: at,
      id: id,
      changes: {
        if ((action == 'start_rest' && full && !done) ||
            (action == 'pause' && phase == 'work' && full && !done)) ...{
          'block_done': true,
          'completed_blocks': completedBlocks + 1,
        },
        if (action == 'end_rest' ||
            (action == 'resume' && phase == 'paused_work' && done)) ...{
          'block_start_us': work.inMicroseconds,
          'block_done': false,
        },
        if (action == 'resume') 'interrupted': false,
      },
    );
  }

  Future<void> event(String action) => _serial(() async {
    if (blocked || !startConfirmed) {
      throw const ApiException(409, 'Sincroniza antes de continuar.');
    }
    await _importNative(action);
    if (!ended) {
      await _settleLocalDeadlines();
      if (action == 'skip_work' &&
          !ended &&
          (phase == 'work' || phase == 'paused_work') &&
          plan.breakMinutes > 0 &&
          !awaitingNextBlockDecision) {
        if (phase == 'paused_work') {
          await _clockEvent('resume', _instant());
        }
        if (phase == 'work') {
          await _clockEvent('start_rest', _instant());
        }
      }
      if (action == 'skip' && !ended) {
        if (phase == 'paused_rest') {
          await _clockEvent('resume', _instant());
        }
        if (phase == 'rest') {
          await _clockEvent('end_rest', _instant());
        } else if (awaitingNextBlockDecision) {
          await _clockEvent('resume', _instant());
        }
      }

      if (!ended &&
          ((action == 'pause' && ['work', 'rest'].contains(phase)) ||
              (action == 'resume' && phase.startsWith('paused_')))) {
        await _clockEvent(action, _instant());
      }
    }
    await _sync();
  });

  Future<void> _settleLocalDeadlines() async {
    if (!timingKnown || _session == null || blocked) return;
    // Record phase boundaries at the actual deadline. A completed rest
    // waits for the user before starting another block.
    if (phase == 'work' && blockElapsed >= plan.focusDuration) {
      final due = _instant().subtract(blockElapsed - plan.focusDuration);
      if (plan.breakMinutes == 0) {
        await _queueFinish(false, due, newClientId());
        return;
      }
      await _clockEvent('start_rest', due);
    }
    if (phase == 'rest' && plan.breakMinutes == 0) {
      // A remote session without a saved rest duration cannot show a
      // zero-duration clock. Preserve its recorded time and close it.
      await _queueFinish(false, _instant(), newClientId());
      return;
    }
    if (phase == 'rest' && restElapsed >= plan.breakDuration) {
      // El descanso termina y la sesión queda esperando la decisión de
      // continuar con otro bloque o terminar por hoy.
      final due = _instant().subtract(restElapsed - plan.breakDuration);
      await _clockEvent('end_rest', due);
      await _clockEvent('pause', due);
    }
  }

  Future<void> _settleDeadline() async {
    if (!await _importNative()) await _settleLocalDeadlines();
    await _sync();
  }

  Future<void> settleDeadline() => _serial(_settleDeadline);

  // Kept for existing callers: skipping rest concludes this cycle.
  Future<void> nextBlock() => finish();

  Future<void> _queueFinish(bool abandoned, DateTime at, String id) async {
    if (ended) return;
    final full =
        phase == 'work' &&
        _workAt(at) -
                Duration(
                  microseconds: _saved?['block_start_us'] as int? ?? 0,
                ) >=
            plan.focusDuration - const Duration(milliseconds: 1) &&
        _saved?['block_done'] != true;
    await _save({
      ..._saved!,
      if (full) 'completed_blocks': completedBlocks + 1,
      if (abandoned) 'dismissed': true,
      'pending': [
        ..._saved!['pending'] as List,
        {
          'kind': 'finish',
          'phase_after': 'ended',
          'body': {
            'client_finish_id': id,
            'outcome': abandoned ? 'abandoned' : 'completed',
            'ended_at': at.toUtc().toIso8601String(),
          },
        },
      ],
    });
  }

  Future<void> finish({bool abandoned = false}) =>
      _serial(() => _finishCurrent(abandoned: abandoned));

  Future<void> _finishCurrent({required bool abandoned}) async {
    if (ended) return;
    if (_session == null || blocked) {
      throw const ApiException(409, 'Sincroniza antes de finalizar.');
    }
    final handled = await _importNative(abandoned ? 'abandoned' : 'completed');
    if (!handled && !ended) {
      await _settleLocalDeadlines();
      await _queueFinish(abandoned, _instant(), newClientId());
    }
    await _sync();
  }

  Future<void> dismiss({String? sessionId}) => _serial(() async {
    if (!exists ||
        !ended ||
        (sessionId != null && nativeSessionId != sessionId)) {
      throw const ApiException(
        409,
        'El resultado ya no corresponde a esta sesión.',
      );
    }
    await _save({..._saved!, 'dismissed': true});
  });

  Future<void> toggleTask(String id) => _serial(() async {
    final goalId = plan.preparation.goalId;
    if (goalId == null || !plan.steps.any((s) => s.id == id)) return;
    final completed = {
      ...(_saved!['completed_steps'] as List? ?? []).cast<String>(),
    };
    final checked = !completed.contains(id);
    await goals.setTaskCompleted(goalId, id, checked);
    if (checked) {
      completed.add(id);
    } else {
      completed.remove(id);
    }
    await _save({..._saved!, 'completed_steps': completed.toList()});
    tasks.setCompleted(
      plan.preparation.activity?.taskCompletionKey ?? '',
      id,
      checked,
    );
  });

  static Json encodePlan(FocusSessionPlan value) => {
    'focus_minutes': value.focusMinutes,
    'break_minutes': value.breakMinutes,
    'quiet': value.quietNotificationsRequested,
    'message': value.message,
    'goal_id': value.preparation.goalId,
    'activity': value.preparation.activity == null
        ? null
        : {
            'id': value.activityId,
            'title': value.title,
            'starts_at': value.preparation.activity!.startsAt.toIso8601String(),
            'category': value.preparation.activity!.category.name,
            'has_fixed_time': value.preparation.activity!.hasFixedTime,
            'goal_id': value.preparation.activity!.goalId,
            'task_id': value.preparation.activity!.taskId,
            'is_agenda_item': value.preparation.activity!.isAgendaItem,
          },
    'steps': [
      for (final step in value.steps) {'id': step.id, 'title': step.title},
    ],
  };

  static FocusSessionPlan decodePlan(Json value) {
    final a = value['activity'] as Json?;
    return FocusSessionPlan(
      preparation: FocusPreparation(
        activity: a == null
            ? null
            : AgendaActivity(
                id: a['id'] as String,
                title: a['title'] as String,
                startsAt: DateTime.parse(a['starts_at'] as String),
                category: AgendaCategory.values.byName(a['category'] as String),
                completed: false,
                hasFixedTime: a['has_fixed_time'] as bool,
                goalId: a['goal_id'] as String?,
                taskId: a['task_id'] as String?,
                isAgendaItem: a['is_agenda_item'] as bool? ?? true,
              ),
        goalId: value['goal_id'] as String?,
        steps: [
          for (final s in (value['steps'] as List).cast<Json>())
            FocusStep(id: s['id'] as String, title: s['title'] as String),
        ],
        suggestedFocusMinutes: value['focus_minutes'] as int,
        suggestedBreakMinutes: value['break_minutes'] as int,
      ),
      focusMinutes: value['focus_minutes'] as int,
      breakMinutes: value['break_minutes'] as int,
      quietNotificationsRequested: value['quiet'] as bool,
      message: value['message'] as String?,
    );
  }
}
