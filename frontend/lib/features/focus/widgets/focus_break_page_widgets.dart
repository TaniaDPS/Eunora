part of '../pages/focus_break_page.dart';

extension _FocusBreakPageWidgets on _EunoraFocusBreakPageState {
  Widget _canvas() {
    final plan = widget.plan;
    final sessions = widget.sessions;
    return AnimatedBuilder(
      animation: Listenable.merge([_timer, ?sessions]),
      builder: (context, _) {
        final status = _timer.status;
        final running = _timer.running;
        final syncNotice =
            sessions != null &&
                (!sessions.timingKnown ||
                    sessions.error != null ||
                    (sessions.pending && !sessions.busy) ||
                    sessions.blocked ||
                    sessions.canDiscardStart ||
                    sessions.interrupted ||
                    sessions.notificationDenied)
            ? FocusSyncNotice(sessions: sessions)
            : null;
        final decision = _awaitingDecision;
        return FocusSessionViewport(
          syncing: sessions?.busy == true && syncNotice == null,
          notice: syncNotice,
          content: FocusSessionContent(
            title: decision ? 'Descanso completado' : 'Descanso entre bloques',
            backLabel: 'Volver del descanso',
            onBack: _finishDay,
            message: plan.message,
            clockLabel: decision ? 'Próximo bloque' : 'Descanso restante',
            clockValue: decision
                ? '${plan.focusMinutes.toString().padLeft(2, '0')}:00'
                : _timer.clockLabel,
            fraction: decision ? 1 : _timer.remainingFraction,
            statusMessage: decision
                ? 'Tu descanso terminó. Puedes hacer otro bloque de enfoque o terminar por hoy.'
                : status == LocalFocusStatus.paused
                ? 'Tu descanso está en pausa.'
                : null,
            activity: FocusActivityTaskSection(
              activityTitle: plan.title,
              maxTitleLines: MediaQuery.textScalerOf(context).scale(14) > 17
                  ? 4
                  : 2,
              currentTaskRow: FocusCurrentTaskRow(
                title:
                    _progress.currentStepTitle ??
                    (plan.steps.isEmpty
                        ? 'Sin tarea asignada'
                        : 'Todas las tareas completadas'),
                expanded: _showTasks,
                showToggle: plan.steps.isNotEmpty,
                onToggle: _toggleTasks,
                toggleKey: const ValueKey('break_tasks_toggle'),
              ),
            ),
            expandedTasks: _showTasks && plan.steps.isNotEmpty
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ColoredBox(
                      color: Colors.white.withValues(alpha: .84),
                      child: FocusTaskList(
                        progress: _progress,
                        shrinkWrap: true,
                        onToggleStep: _toggleStep,
                      ),
                    ),
                  )
                : null,
          ),
          controls: FocusSessionControls(
            pauseKey: const ValueKey('break_pause_toggle'),
            finishKey: const ValueKey('break_finish'),
            pauseLabel: decision
                ? 'Hacer otro bloque'
                : running
                ? 'Pausar descanso'
                : 'Reanudar descanso',
            onPause: decision
                ? _continueWithNextBlock
                : (running ? _pauseTimer : _resumeTimer),
            finishLabel: 'Terminar por hoy',
            onFinish: decision ? _showSummary : _finishDay,
            onSkip: decision ? null : _skipBreak,
          ),
        );
      },
    );
  }
}
