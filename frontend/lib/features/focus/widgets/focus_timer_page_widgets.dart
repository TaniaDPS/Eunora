part of '../pages/focus_timer_page.dart';

extension _FocusTimerPageWidgets on _EunoraFocusTimerPageState {
  Widget _canvas() {
    final plan = widget.plan;
    return AnimatedBuilder(
      animation: _timer,
      builder: (context, _) {
        final status = _timer.status;
        final running = _timer.running;
        final title = status == LocalFocusStatus.timeUp
            ? '¡Tiempo de enfoque completado!'
            : status == LocalFocusStatus.paused
            ? 'Sesión en pausa'
            : 'Confía en tu progreso, estás haciendo un gran trabajo';
        // El encabezado conserva la composición de Figma. A partir del
        // objetivo, las secciones se distribuyen por altura real.
        return Stack(
          children: [
            // Mantiene el lienzo en 800 de alto como mínimo, sin limitar
            // el crecimiento del contenido cuando se abre la lista.
            const SizedBox(width: 360, height: 800),
            // El fondo conserva la altura de diseño aunque la lista crezca.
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
                          width: 24,
                          height: 24,
                          fit: BoxFit.contain,
                          colorBlendMode: BlendMode.srcIn,
                        ),
                      ),
                      _at(
                        5,
                        9,
                        49,
                        53,
                        _tap(_leave, 'Volver a Preparar enfoque'),
                      ),
                      _text('Enfoque en curso', 62, 26, 18, FontWeight.w600),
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

                      // Anillo central: el valor real cambia con el tiempo restante.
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
                        'Tiempo restante',
                        136,
                        253,
                        11,
                        FontWeight.w400,
                        color: _EunoraFocusTimerPageState._secondary,
                      ),
                      _at(
                        79,
                        270,
                        202,
                        48,
                        Center(
                          child: Text(
                            widget.sessions != null &&
                                    !widget.sessions!.timingKnown
                                ? '--:--'
                                : _timer.clockLabel,
                            style: _style(32, FontWeight.w700),
                          ),
                        ),
                      ),
                      _at(
                        74,
                        443,
                        212,
                        49,
                        Center(
                          child: Text(
                            title,
                            textAlign: TextAlign.center,
                            maxLines: 2,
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

  /// Parte variable del reloj. La tarea larga y «Ver más» ocupan la altura
  /// necesaria; la lista, avisos y acciones dejan de superponerse.
  Widget _adaptiveBottomContent(
    LocalFocusStatus status,
    bool running,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (widget.sessions != null) FocusSyncNotice(sessions: widget.sessions!),
      if (widget.sessions != null)
        TextButton.icon(
          key: const Key('focus-test-notice'),
          onPressed: _testNotice,
          icon: const Icon(Icons.notifications_active_outlined),
          label: const Text('Probar aviso en 10 segundos'),
        ),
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
              expanded: _expandedTasks,
              showToggle: widget.plan.steps.isNotEmpty,
              onToggle: _toggleTasks,
              toggleKey: const ValueKey('focus_tasks_toggle'),
            ),
          ),
        ),
      ),
      if (_expandedTasks && widget.plan.steps.isNotEmpty)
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
      Padding(
        padding: const EdgeInsets.only(left: 84, right: 23),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 25),
          child: Row(
            children: [
              Image.asset(
                'assets/icons/features/notification.png',
                width: 19,
                height: 19,
                fit: BoxFit.contain,
                color: _EunoraFocusTimerPageState._secondary,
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
                    color: _EunoraFocusTimerPageState._ink,
                  ),
                  softWrap: true,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 4),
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
                      color: _EunoraFocusTimerPageState._green,
                    ),
                  ),
                  child: InkWell(
                    onTap: status == LocalFocusStatus.timeUp
                        ? (widget.plan.breakDuration == Duration.zero
                              ? _restartFocus
                              : null)
                        : (running ? _pauseTimer : _resumeTimer),
                    borderRadius: BorderRadius.circular(16),
                    child: Center(
                      child: Text(
                        running
                            ? 'Pausar sesión'
                            : status == LocalFocusStatus.timeUp
                            ? (widget.plan.breakDuration == Duration.zero
                                  ? 'Otro bloque'
                                  : 'Tiempo cumplido')
                            : 'Reanudar sesión',
                        style: _style(
                          14,
                          FontWeight.w600,
                          color: _EunoraFocusTimerPageState._green,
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
                  color: _EunoraFocusTimerPageState._green,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    onTap: _finish,
                    borderRadius: BorderRadius.circular(16),
                    child: Center(
                      child: Text(
                        'Finalizar sesión',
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
            color: _EunoraFocusTimerPageState._secondary,
          ),
        ),
      ),
      const SizedBox(height: 11),
    ],
  );

  Widget _tap(VoidCallback callback, String label) => Semantics(
    label: label,
    button: true,
    child: Material(
      color: Colors.transparent,
      child: InkWell(onTap: callback),
    ),
  );

  Widget _at(double x, double y, double w, double h, Widget child) =>
      Positioned(left: x, top: y, width: w, height: h, child: child);

  Widget _text(
    String label,
    double x,
    double y,
    double size,
    FontWeight weight, {
    Color color = _EunoraFocusTimerPageState._ink,
    double? width,
  }) => Positioned(
    left: x,
    top: y,
    width: width,
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _style(size, weight, color: color),
    ),
  );

  TextStyle _style(
    double size,
    FontWeight weight, {
    Color color = _EunoraFocusTimerPageState._ink,
    double height = 1.17,
  }) => EunoraTypography.bodyStyle.copyWith(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
  );
}
