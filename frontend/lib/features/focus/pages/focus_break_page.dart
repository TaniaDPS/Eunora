import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/api/api_focus_sessions.dart';
import '../../../core/api/focus_sync_notice.dart';

import '../domain/focus_session_plan.dart';
import '../domain/focus_session_progress.dart';
import '../widgets/focus_task_list.dart';
import '../widgets/focus_current_task_row.dart';
import '../widgets/focus_activity_task_section.dart';
import '../widgets/focus_canvas_viewport.dart';
import '../widgets/focus_session_layout.dart';
import '../controllers/focus_timer_controller.dart';

part '../widgets/focus_break_page_widgets.dart';

/// Transición automática o solicitada al terminar/saltar el descanso.
/// La página que lo abrió decide qué navegación realizar después.
enum FocusBreakResult { nextBlock, finish }

/// Figma: 02.4 · Enfoque · Descanso entre bloques (nodo 1:175, 360×800).
/// Reuses the local demo clock or the persisted API rest state.
class EunoraFocusBreakPage extends StatefulWidget {
  const EunoraFocusBreakPage({
    super.key,
    required this.plan,
    this.sessions,
    this.progress,
    this.debugBreakDuration,
  });

  final FocusSessionPlan plan;
  final ApiFocusSessions? sessions;
  final FocusSessionProgress? progress;

  /// Permite probar el vencimiento sin esperar varios minutos; no se configura en producción.
  final Duration? debugBreakDuration;

  @override
  State<EunoraFocusBreakPage> createState() => _EunoraFocusBreakPageState();
}

class _EunoraFocusBreakPageState extends State<EunoraFocusBreakPage>
    with WidgetsBindingObserver {
  static const _background = Color(0xFFF7FAF9);

  late final FocusTimerController _timer;
  late final FocusSessionProgress _progress;
  bool _showTasks = false;
  bool _closing = false;
  bool _confirmingFinish = false;
  bool _acting = false;
  bool _restRecorded = false;
  bool _decisionAlerted = false;

  bool get _awaitingDecision =>
      widget.sessions?.awaitingNextBlockDecision == true ||
      (widget.sessions == null && _timer.timeUp);

  @override
  void initState() {
    super.initState();
    _progress = widget.progress ?? FocusSessionProgress(widget.plan);
    // Reutilizamos el mismo controlador de 02.3, con duración de descanso.
    _timer = FocusTimerController(
      widget.plan,
      duration: widget.debugBreakDuration ?? widget.plan.breakDuration,
      elapsedProvider: widget.sessions == null
          ? null
          : () => widget.sessions!.restElapsed,
      statusProvider: widget.sessions == null
          ? null
          : () => widget.sessions!.clockStatus(rest: true),
    );
    _timer.addListener(_onTick);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.sessions != null) {
      if (state == AppLifecycleState.resumed) _command(widget.sessions!.retry);
      return;
    }
    // Backgrounding does not pause the confirmed rest interval either.
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.removeListener(_onTick);
    _timer.dispose();
    super.dispose();
  }

  Future<void> _resolveBreak(FocusBreakResult decision) async {
    if (_closing) return;
    _recordLocalRest();
    if (decision == FocusBreakResult.finish &&
        widget.sessions != null &&
        !await _command(widget.sessions!.finish)) {
      return;
    }
    if (!mounted) return;
    setState(() => _closing = true);
    if (decision == FocusBreakResult.finish) _timer.finish();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(decision);
    });
  }

  Future<void> _skipBreak() async {
    if (_closing || _acting) return;
    final sessions = widget.sessions;
    if (sessions != null) {
      final applied = await _command(() async {
        await sessions.event('skip');
        if (sessions.blocked || sessions.pending || sessions.phase != 'work') {
          throw StateError('No se pudo confirmar el siguiente bloque.');
        }
      });
      if (!applied) return;
    }
    if (!mounted) return;
    await _resolveBreak(FocusBreakResult.nextBlock);
  }

  Future<void> _continueWithNextBlock() async {
    if (widget.sessions != null) {
      if (!await _command(() => widget.sessions!.event('resume'))) return;
    }
    if (!mounted) return;
    _resolveBreak(FocusBreakResult.nextBlock);
  }

  void _showSummary() => _resolveBreak(FocusBreakResult.finish);

  void _recordLocalRest() {
    if (_restRecorded || widget.sessions != null) return;
    _restRecorded = true;
    _progress.recordRest(_timer.elapsed);
  }

  Future<void> _announceDecision() async {
    if (_decisionAlerted) return;
    _decisionAlerted = true;
    await HapticFeedback.lightImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Tu descanso terminó. Puedes iniciar otro bloque o terminar por hoy.',
        ),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _onTick() {
    if (!mounted || _closing || _acting || _confirmingFinish) return;
    final sessions = widget.sessions;
    if (sessions == null) {
      if (_timer.timeUp) {
        _recordLocalRest();
        _announceDecision();
        setState(() {});
      }
      return;
    }
    if (sessions.busy || sessions.blocked) return;
    if (sessions.ended) {
      _resolveBreak(FocusBreakResult.finish);
    } else if (sessions.awaitingNextBlockDecision) {
      _announceDecision();
      setState(() {});
    } else if (!sessions.inRest) {
      // A choice made in the notification resumes the same focus session.
      _resolveBreak(FocusBreakResult.nextBlock);
    } else if (_timer.timeUp) {
      _completeRest();
    }
  }

  Future<void> _completeRest() async {
    if (await _command(widget.sessions!.settleDeadline) &&
        mounted &&
        !widget.sessions!.inRest) {
      _onTick();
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
            content: Text('No pudimos aplicar la acción. Reintenta.'),
          ),
        );
      }
      return false;
    } finally {
      _acting = false;
      if (mounted) setState(() {});
    }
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
      await _command(() => widget.sessions!.event('resume'));
    } else {
      _timer.resume();
    }
  }

  Future<void> _finishDay() async {
    if (_closing || _confirmingFinish) return;
    _confirmingFinish = true;
    final wasRunning = _timer.running;
    await _pauseTimer();
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Terminar por hoy?'),
        content: Text(
          widget.sessions != null
              ? 'Finalizarás el descanso y guardarás la sesión.'
              : 'Finalizarás el descanso y la sesión local. '
                    'Todavía no se registra el progreso en el backend.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Seguir aquí'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Terminar'),
          ),
        ],
      ),
    );
    _confirmingFinish = false;
    if (!mounted) return;
    if (confirmed != true) {
      if (wasRunning) await _resumeTimer();
      return;
    }
    _showSummary();
  }

  void _toggleTasks() => setState(() => _showTasks = !_showTasks);

  Future<void> _toggleStep(String id) async {
    if (widget.sessions != null) {
      await _command(() => widget.sessions!.toggleTask(id));
    } else {
      setState(() => _progress.toggleStep(id));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _background,
    body: Stack(
      fit: StackFit.expand,
      children: [
        // Fondo oficial de Descanso entre bloques.
        Positioned.fill(
          child: IgnorePointer(
            child: Image.asset(
              'assets/images/backgrounds/tea_background_break_timer.png',
              key: const ValueKey('focus_break_background_image'),
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
            ),
          ),
        ),

        // Degradado continuo hacia el fondo claro de Eunora.
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              key: const ValueKey('focus_break_background_gradient'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55, 0.85, 1.0],
                  colors: [
                    _background.withValues(alpha: 0.35),
                    _background.withValues(alpha: 0.20),
                    _background.withValues(alpha: 0.90),
                    _background,
                  ],
                ),
              ),
            ),
          ),
        ),

        // Contenido original protegido por SafeArea.
        SafeArea(
          child: PopScope(
            canPop: _closing,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && !_closing) _finishDay();
            },
            child: _canvas(),
          ),
        ),
      ],
    ),
  );
}
