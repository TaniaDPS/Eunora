import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/focus_session_plan.dart';

enum LocalFocusStatus { running, paused, timeUp, finished }

/// Local demo timer; API providers supply elapsed time and status from its journal.
/// Stopwatch evita perder la medición del tiempo mientras el proceso está activo,
/// incluso si el refresco visual de los segundos es demorado por el sistema.
class FocusTimerController extends ChangeNotifier {
  FocusTimerController(
    this.plan, {
    Duration? duration,
    this.elapsedProvider,
    this.statusProvider,
  }) : _duration = duration ?? plan.focusDuration {
    if (_duration <= Duration.zero) {
      throw ArgumentError.value(
        _duration,
        'duration',
        'La duración debe ser positiva',
      );
    }
    if (elapsedProvider == null) _clock.start();
    _startTick();
  }

  final FocusSessionPlan plan;
  final Duration Function()? elapsedProvider;
  final LocalFocusStatus Function()? statusProvider;
  final Duration _duration;
  final Stopwatch _clock = Stopwatch();
  Timer? _ticker;
  Duration _accumulated = Duration.zero;
  LocalFocusStatus _status = LocalFocusStatus.running;

  LocalFocusStatus get status => statusProvider?.call() ?? _status;
  bool get running => status == LocalFocusStatus.running;
  bool get paused => status == LocalFocusStatus.paused;
  bool get timeUp => status == LocalFocusStatus.timeUp;
  bool get finished => status == LocalFocusStatus.finished;

  Duration get elapsed {
    final value = elapsedProvider?.call() ?? (_accumulated + _clock.elapsed);
    return value > _duration ? _duration : value;
  }

  Duration get remaining {
    final value = _duration - elapsed;
    return value.isNegative ? Duration.zero : value;
  }

  double get remainingFraction =>
      (remaining.inMilliseconds / _duration.inMilliseconds)
          .clamp(0.0, 1.0)
          .toDouble();

  String get clockLabel {
    final seconds = (remaining.inMilliseconds / 1000).ceil();
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${rest.toString().padLeft(2, '0')}';
  }

  void _startTick() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (elapsedProvider != null) {
        notifyListeners();
        return;
      }
      if (remaining == Duration.zero) {
        _accumulated = _duration;
        _clock.stop();
        _clock.reset();
        _ticker?.cancel();
        _status = LocalFocusStatus.timeUp;
      }
      notifyListeners();
    });
  }

  void pause() {
    if (!running) return;
    _accumulated = elapsed;
    _clock.stop();
    _clock.reset();
    _ticker?.cancel();
    _status = LocalFocusStatus.paused;
    notifyListeners();
  }

  void resume() {
    if (!paused) return;
    _status = LocalFocusStatus.running;
    _clock.start();
    _startTick();
    notifyListeners();
  }

  /// Finalización local, sin afirmar que el servidor la haya guardado.
  void finish() {
    if (finished) return;
    if (running) {
      _accumulated = elapsed;
    }
    _clock.stop();
    _clock.reset();
    _ticker?.cancel();
    _status = LocalFocusStatus.finished;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _clock.stop();
    super.dispose();
  }
}
