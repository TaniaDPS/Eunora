import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/api/api_focus_sessions.dart';
import '../../../core/api/focus_sync_notice.dart';
import '../../../core/reminders/focus_system_notice.dart';
import '../../../core/reminders/android_reminders.dart';

import '../domain/focus_session_plan.dart';
import '../domain/focus_session_progress.dart';
import 'focus_result_page.dart';
import '../controllers/focus_timer_controller.dart';
import '../widgets/focus_session_layout.dart';
import '../widgets/focus_task_list.dart';
import '../widgets/focus_current_task_row.dart';
import '../widgets/focus_activity_task_section.dart';
import '../widgets/focus_canvas_viewport.dart';
import 'focus_break_page.dart';

part '../widgets/focus_timer_page_widgets.dart';

/// Figma 02.3 · Enfoque / Temporizador (nodo 1:199; 360x800).
/// Reuses the local clock in demo and the persisted focus protocol in API mode.
class EunoraFocusTimerPage extends StatefulWidget {
  const EunoraFocusTimerPage({
    super.key,
    required this.plan,
    this.sessions,
    this.progress,
    this.onTabSelected,
    this.onPreparationRefresh,
  });

  final FocusSessionPlan plan;
  final ApiFocusSessions? sessions;
  final FocusSessionProgress? progress;
  final ValueChanged<int>? onTabSelected;
  final VoidCallback? onPreparationRefresh;

  @override
  State<EunoraFocusTimerPage> createState() => _EunoraFocusTimerPageState();
}

class _EunoraFocusTimerPageState extends State<EunoraFocusTimerPage>
    with WidgetsBindingObserver {
  static const _bg = Color(0xFFF7FAF9);

  late final FocusTimerController _timer;
  late final FocusSessionProgress _progress;
  bool _blockRecorded = false;
  bool _expandedTasks = false;
  bool _allowPop = false;
  bool _breakRequested = false;
  bool _acting = false;
  bool _showingResult = false;

  @override
  void initState() {
    super.initState();
    _progress = widget.progress ?? FocusSessionProgress(widget.plan);
    final sessions = widget.sessions;
    _timer = FocusTimerController(
      widget.plan,
      elapsedProvider: sessions == null ? null : () => sessions.blockElapsed,
      statusProvider: sessions == null ? null : () => sessions.clockStatus(),
    );
    _timer.addListener(_onTimerChange);
    WidgetsBinding.instance.addObserver(this);
    if (sessions?.ended == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showResult());
    } else if (sessions != null &&
        (sessions.inRest || sessions.awaitingNextBlockDecision) &&
        widget.plan.breakMinutes > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_breakRequested) {
          _breakRequested = true;
          _openBreak();
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.sessions != null) {
      if (state == AppLifecycleState.resumed) _command(widget.sessions!.retry);
      return;
    }
    // Leaving Eunora is not an explicit pause. Stopwatch keeps elapsed time
    // while Flutter's visual ticks are suspended by Android.
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.removeListener(_onTimerChange);
    _timer.dispose();
    super.dispose();
  }

  void _onTimerChange() {
    if (!mounted || _acting || _breakRequested || _showingResult) return;
    final sessions = widget.sessions;
    if (sessions != null) {
      if (sessions.busy || sessions.blocked || !sessions.exists) return;
      if (sessions.ended) {
        _showResult();
        return;
      }
      if ((sessions.inRest || sessions.awaitingNextBlockDecision) &&
          widget.plan.breakMinutes > 0) {
        _breakRequested = true;
        _openBreak();
        return;
      }
      if (_timer.timeUp) _completeRemoteBlock();
      return;
    }
    if (!_timer.timeUp) return;
    _breakRequested = true;
    _recordCurrentBlock();
    if (widget.plan.breakDuration == Duration.zero) {
      _showResult();
    } else {
      _openBreak();
    }
  }

  Future<void> _completeRemoteBlock() async {
    if (!await _command(widget.sessions!.settleDeadline)) return;
    if (mounted) _onTimerChangeAfterCommand();
  }

  void _onTimerChangeAfterCommand() {
    if (widget.sessions!.ended ||
        widget.sessions!.inRest ||
        widget.sessions!.awaitingNextBlockDecision) {
      _onTimerChange();
    }
  }

  Future<bool> _command(Future<void> Function() action) async {
    if (_acting) return false;
    _acting = true;
    try {
      await action();
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos aplicar la acción. Revisa la conexión y reintenta.',
            ),
          ),
        );
      }
      return false;
    } finally {
      _acting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _skipFocusForDemo() async {
    if (!kDebugMode || _acting || _breakRequested) return;
    final sessions = widget.sessions;
    if (sessions == null) return;
    final applied = await _command(() => sessions.event('skip_work'));
    if (mounted && applied) _onTimerChangeAfterCommand();
  }

  Future<void> _pauseTimer() async {
    if (widget.sessions != null) {
      if (_timer.running) await _command(() => widget.sessions!.event('pause'));
    } else {
      _timer.pause();
    }
  }

  Future<void> _resumeTimer() async {
    if (widget.sessions != null) {
      if (widget.sessions!.inRest) {
        return;
      }
      await _command(() => widget.sessions!.event('resume'));
    } else {
      _timer.resume();
    }
  }

  Future<void> _openBreak() async {
    if (!mounted) return;
    // Haptics are optional; a platform response must not gate navigation.
    HapticFeedback.lightImpact().ignore();
    final outcome = await Navigator.of(context).push<FocusBreakResult>(
      MaterialPageRoute(
        builder: (_) => EunoraFocusBreakPage(
          plan: widget.plan,
          progress: _progress,
          sessions: widget.sessions,
        ),
      ),
    );
    if (!mounted) return;
    _breakRequested = false;
    if (outcome == FocusBreakResult.nextBlock) {
      _blockRecorded = false;
      if (widget.sessions != null) {
        setState(() {});
        return;
      }
      Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute(
          builder: (_) => EunoraFocusTimerPage(
            plan: widget.plan,
            progress: _progress,
            sessions: widget.sessions,
            onTabSelected: widget.onTabSelected,
            onPreparationRefresh: widget.onPreparationRefresh,
          ),
        ),
      );
      return;
    }
    if (outcome == FocusBreakResult.finish) {
      _timer.finish();
      _showResult();
    }
  }

  void _recordCurrentBlock() {
    if (widget.sessions != null) {
      _progress.restoreDuration(
        widget.sessions!.workElapsed,
        widget.sessions!.completedBlocks,
        known: widget.sessions!.timingKnown,
        rest: widget.sessions!.totalRestElapsed,
      );
      return;
    }
    if (_blockRecorded) return;
    _blockRecorded = true;
    _progress.recordFocusBlock(
      elapsed: _timer.elapsed,
      completed: _timer.timeUp,
    );
  }

  void _showResult() {
    if (!mounted || _showingResult) return;
    if (widget.sessions != null &&
        (!widget.sessions!.exists || !widget.sessions!.ended)) {
      return;
    }
    _showingResult = true;
    _recordCurrentBlock();
    final progress = _progress;
    final onTabSelected = widget.onTabSelected;
    final onPreparationRefresh = widget.onPreparationRefresh;
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute(
        builder: (_) => EunoraFocusResultPage(
          progress: progress,
          sessions: widget.sessions,
          onTabSelected: onTabSelected,
          onPreparationRefresh: onPreparationRefresh,
          onContinue: (resultContext) {
            Navigator.of(resultContext).pop();
            onPreparationRefresh?.call();
          },
        ),
      ),
    );
  }

  void _closePage() {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _leave() async {
    if (_timer.timeUp) {
      if (widget.sessions != null) {
        if (!await _command(widget.sessions!.finish)) return;
      }
      // A completed block should never be discarded by Android Back.
      _showResult();
      return;
    }
    if (_timer.finished) {
      if (mounted) _closePage();
      return;
    }
    // Pausar antes del diálogo evita registrar tiempo durante la confirmación.
    final wasRunning = _timer.running;
    await _pauseTimer();
    if (!mounted) return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Salir de la sesión?'),
        content: Text(
          widget.sessions != null
              ? 'La sesión se guardará como abandonada. Las tareas conservan su estado.'
              : 'Se descartará esta sesión de demostración. '
                    'No se registrará progreso en el backend.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Seguir aquí'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Salir'),
          ),
        ],
      ),
    );
    if (!mounted) return;

    if (leave == true) {
      if (widget.sessions != null &&
          !await _command(() => widget.sessions!.finish(abandoned: true))) {
        return;
      }
      _showingResult = true;
      _timer.finish();
      _closePage();
    } else if (wasRunning) {
      await _resumeTimer();
    }
  }

  Future<void> _finish() async {
    if (_timer.finished) return;
    final wasRunning = _timer.running;
    await _pauseTimer();
    if (!mounted) return;
    final finish = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Finalizar sesión?'),
        content: Text(
          widget.sessions != null
              ? 'Finalizarás la sesión. Si no hay conexión, quedará pendiente de sincronizar.'
              : 'Finalizará el temporizador local. '
                    'Esta versión todavía no registra sesiones en FastAPI.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Finalizar'),
          ),
        ],
      ),
    );
    if (!mounted) return;

    if (finish == true) {
      if (widget.sessions != null && !await _command(widget.sessions!.finish)) {
        return;
      }
      _recordCurrentBlock();
      _timer.finish();
      _showResult();
    } else if (wasRunning) {
      await _resumeTimer();
    }
  }

  void _toggleTasks() => setState(() => _expandedTasks = !_expandedTasks);

  Future<void> _testNotice() async {
    String message;
    try {
      final access = await const AndroidReminders().requestPermission();
      if (access['permission'] != 'granted') {
        message = 'Activa las notificaciones para probar el aviso.';
      } else {
        final scheduled = await FocusSystemNotice.test();
        message = scheduled
            ? 'Aviso de prueba en 10 segundos. Puedes abrir otra app; no se guardará como intervención.'
            : 'Inicia un foco confirmado con más de 10 segundos restantes para probar el aviso.';
      }
    } catch (_) {
      message = 'No pudimos programar la prueba. Reintenta.';
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _toggleStep(String id) async {
    if (widget.sessions != null) {
      await _command(() => widget.sessions!.toggleTask(id));
    } else {
      setState(() => _progress.toggleStep(id));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _bg,
    body: Stack(
      fit: StackFit.expand,
      children: [
        // Fondo oficial de Enfoque en curso.
        Positioned.fill(
          child: IgnorePointer(
            child: Image.asset(
              'assets/images/backgrounds/sunrise_lake_background_focus_timer.png',
              key: const ValueKey('focus_timer_background_image'),
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
            ),
          ),
        ),

        // Degradado continuo sobre toda la pantalla.
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              key: const ValueKey('focus_timer_background_gradient'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55, 0.85, 1.0],
                  colors: [
                    const Color(0xFFF7FAF9).withValues(alpha: 0.35),
                    const Color(0xFFF7FAF9).withValues(alpha: 0.20),
                    const Color(0xFFF7FAF9).withValues(alpha: 0.90),
                    const Color(0xFFF7FAF9),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Contenido protegido por SafeArea.
        SafeArea(
          child: PopScope(
            canPop: _allowPop,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _leave();
            },
            child: _canvas(),
          ),
        ),
      ],
    ),
  );
}
