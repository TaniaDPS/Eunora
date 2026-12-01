part of '../pages/focus_break_page.dart';

extension _FocusBreakPageWidgets on _EunoraFocusBreakPageState {
  Widget _canvas() {
    final plan = widget.plan;
    return AnimatedBuilder(
      animation: _timer,
      builder: (context, _) {
        final status = _timer.status;
        final running = _timer.running;
        final title = status == LocalFocusStatus.timeUp
            ? 'Descanso terminado. ¿Quieres realizar otro bloque de enfoque?'
            : status == LocalFocusStatus.paused
            ? 'Tu descanso está en pausa.'
            : 'Puedes relajarte. Al terminar, decidirás si quieres continuar.';
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // Mantiene el lienzo en 800 de alto como mínimo, sin limitar
            // el crecimiento del contenido cuando se abre la lista.
            const SizedBox(width: 360, height: 800),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 526,
                  child: Stack(
                    children: [
                      _at(
                        17,
                        26,
                        22,
                        22,

                        Image.asset(
                          'assets/icons/actions/back.png',
                          width: 22,
                          height: 22,
                          fit: BoxFit.contain,
                          colorBlendMode: BlendMode.srcIn,
                        ),
                      ),
                      _at(
                        5,
                        9,
                        49,
                        53,
                        _tap(_finishDay, 'Volver del descanso'),
                      ),
                      _text(
                        'Descanso entre bloques',
                        62,
                        26,
                        18,
                        FontWeight.w600,
                      ),
                      _text('Mi mensaje', 146, 65, 11, FontWeight.w500),
                      _at(
                        51,
                        84,
                        258,
                        44,
                        Center(
                          child: Text(
                            plan.message?.trim().isNotEmpty == true
                                ? '“${plan.message!.trim()}”'
                                : 'Este momento es para ti.',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _style(16, FontWeight.w600, height: 1.2),
                          ),
                        ),
                      ),
                      _at(
                        37,
                        142,
                        284,
                        284,
                        CustomPaint(
                          painter: FocusRingPainter(
                            fraction: _timer.remainingFraction,
                          ),
                        ),
                      ),
                      _text(
                        'Descanso restante',
                        130,
                        253,
                        11,
                        FontWeight.w400,
                        color: _EunoraFocusBreakPageState._secondary,
                      ),
                      _at(
                        79,
                        266,
                        202,
                        48,
                        Center(
                          child: Text(
                            _timer.clockLabel,
                            style: _style(32, FontWeight.w700),
                          ),
                        ),
                      ),
                      _at(
                        65,
                        443,
                        230,
                        58,
                        Center(
                          child: Text(
                            title,
                            textAlign: TextAlign.center,
                            maxLines: 3,
                            style: _style(14, FontWeight.w300, height: 1.2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _adaptiveBottomContent(status, running),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _adaptiveBottomContent(
    LocalFocusStatus status,
    bool running,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (widget.sessions != null) FocusSyncNotice(sessions: widget.sessions!),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 26),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 90),
          child: FocusActivityTaskSection(
            activityTitle: widget.plan.title,
            currentTaskRow: FocusCurrentTaskRow(
              title:
                  _progress.currentStepTitle ??
                  (widget.plan.steps.isEmpty
                      ? 'Sin tarea asignada'
                      : 'Todas las tareas completadas'),
              expanded: _showTasks,
              showToggle: widget.plan.steps.isNotEmpty,
              onToggle: _toggleTasks,
              toggleKey: const ValueKey('break_tasks_toggle'),
            ),
          ),
        ),
      ),
      if (_showTasks && widget.plan.steps.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 26),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .84),
              ),
              child: FocusTaskList(
                progress: _progress,
                shrinkWrap: true,
                onToggleStep: _toggleStep,
              ),
            ),
          ),
        ),
      const SizedBox(height: 8),
      if (status != LocalFocusStatus.timeUp)
        SizedBox(
          height: 28,
          child: Center(
            child: SizedBox(
              width: 122,
              height: 28,
              child: _tap(
                _nextBlock,
                'Saltar descanso',
                key: const ValueKey('break_skip'),
                child: Center(
                  child: Text(
                    'Saltar descanso',
                    style: _style(
                      10,
                      FontWeight.w500,
                      color: _EunoraFocusBreakPageState._green,
                    ).copyWith(decoration: TextDecoration.underline),
                  ),
                ),
              ),
            ),
          ),
        )
      else
        const SizedBox(height: 28),
      Padding(
        padding: const EdgeInsets.only(left: 94, right: 21),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 25),
          child: Row(
            children: [
              Image.asset(
                'assets/icons/features/notification.png',
                width: 19,
                height: 19,
                fit: BoxFit.contain,
                color: _EunoraFocusBreakPageState._secondary,
                colorBlendMode: BlendMode.srcIn,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  widget.sessions != null
                      ? 'No molestar se administra desde Android'
                      : widget.plan.quietNotificationsRequested
                      ? 'Silenciar avisos: pendiente de Android ›'
                      : 'Avisos sin silenciar ›',
                  style: _style(
                    11,
                    FontWeight.w400,
                    color: _EunoraFocusBreakPageState._ink,
                  ),
                  softWrap: true,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(
                      color: _EunoraFocusBreakPageState._green,
                    ),
                  ),
                  child: InkWell(
                    key: const ValueKey('break_pause_toggle'),
                    onTap: status == LocalFocusStatus.timeUp
                        ? _nextBlock
                        : (running ? _pauseTimer : _resumeTimer),
                    borderRadius: BorderRadius.circular(16),
                    child: Center(
                      child: Text(
                        status == LocalFocusStatus.timeUp
                            ? 'Otro bloque'
                            : running
                            ? 'Pausar descanso'
                            : 'Reanudar descanso',
                        style: _style(
                          14,
                          FontWeight.w600,
                          color: _EunoraFocusBreakPageState._green,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Material(
                  color: _EunoraFocusBreakPageState._green,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    key: const ValueKey('break_finish'),
                    onTap: status == LocalFocusStatus.timeUp
                        ? _showSummary
                        : _finishDay,
                    borderRadius: BorderRadius.circular(16),
                    child: Center(
                      child: Text(
                        status == LocalFocusStatus.timeUp
                            ? 'Ver resumen'
                            : 'Terminar por hoy',
                        style: _style(14, FontWeight.w600, color: Colors.white),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 5),
      Center(
        child: Text(
          'Puedes pausar cuando lo necesites.',
          style: _style(
            11,
            FontWeight.w400,
            color: _EunoraFocusBreakPageState._secondary,
          ),
        ),
      ),
      const SizedBox(height: 11),
    ],
  );

  Widget _tap(VoidCallback callback, String label, {Widget? child, Key? key}) =>
      Semantics(
        label: label,
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(key: key, onTap: callback, child: child),
        ),
      );

  Widget _at(double x, double y, double w, double h, Widget child) =>
      Positioned(left: x, top: y, width: w, height: h, child: child);

  Widget _text(
    String text,
    double x,
    double y,
    double size,
    FontWeight weight, {
    Color color = _EunoraFocusBreakPageState._ink,
    double? width,
  }) => Positioned(
    left: x,
    top: y,
    width: width,
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _style(size, weight, color: color),
    ),
  );

  TextStyle _style(
    double size,
    FontWeight weight, {
    Color color = _EunoraFocusBreakPageState._ink,
    double height = 1.17,
  }) => EunoraTypography.bodyStyle.copyWith(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
  );
}
