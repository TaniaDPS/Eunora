part of '../pages/focus_timer_page.dart';

extension _FocusTimerPageWidgets on _EunoraFocusTimerPageState {
  Widget _canvas() {
    final plan = widget.plan;
    final sessions = widget.sessions;
    // La prueba manual no forma parte del flujo normal, ni siquiera en debug.
    const testNotice =
        kDebugMode && bool.fromEnvironment('EUNORA_FOCUS_TEST_NOTICE');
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
        return FocusSessionViewport(
          syncing: sessions?.busy == true && syncNotice == null,
          notice: syncNotice != null || (testNotice && sessions != null)
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ?syncNotice,
                    if (testNotice && sessions != null)
                      TextButton.icon(
                        key: const Key('focus-test-notice'),
                        onPressed: _testNotice,
                        icon: const Icon(Icons.notifications_active_outlined),
                        label: const Text('Probar aviso en 10 segundos'),
                      ),
                  ],
                )
              : null,
          content: FocusSessionContent(
            title: 'Enfoque en curso',
            backLabel: 'Volver a Preparar enfoque',
            onBack: _leave,
            message: plan.message,
            clockLabel: 'Tiempo restante',
            clockValue: sessions != null && !sessions.timingKnown
                ? '--:--'
                : _timer.clockLabel,
            fraction: _timer.remainingFraction,
            statusMessage: status == LocalFocusStatus.timeUp
                ? '¡Tiempo de enfoque completado!'
                : status == LocalFocusStatus.paused
                ? 'Sesión en pausa'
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
                expanded: _expandedTasks,
                showToggle: plan.steps.isNotEmpty,
                onToggle: _toggleTasks,
                toggleKey: const ValueKey('focus_tasks_toggle'),
              ),
            ),
            expandedTasks: _expandedTasks && plan.steps.isNotEmpty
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
            pauseKey: const ValueKey('focus_pause_toggle'),
            finishKey: const ValueKey('focus_finish'),
            pauseLabel: running
                ? 'Pausar sesión'
                : status == LocalFocusStatus.timeUp
                ? 'Tiempo cumplido'
                : 'Reanudar sesión',
            onPause: status == LocalFocusStatus.timeUp
                ? null
                : (running ? _pauseTimer : _resumeTimer),
            finishLabel: 'Finalizar sesión',
            onFinish: _finish,
            skipLabel: 'Saltar enfoque',
            // Visible en debug y producción durante todo el bloque de enfoque.
            // Solo se deshabilita mientras una orden está sincronizándose.
            onSkip:
                sessions != null &&
                    sessions.startConfirmed &&
                    !sessions.ended &&
                    !sessions.inRest &&
                    plan.breakMinutes > 0
                ? _skipFocusForDemo
                : null,
            skipEnabled:
                sessions != null &&
                !sessions.busy &&
                !sessions.blocked &&
                !sessions.pending,
          ),
        );
      },
    );
  }
}
