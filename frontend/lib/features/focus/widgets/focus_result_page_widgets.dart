part of '../pages/focus_result_page.dart';

extension _FocusResultPageWidgets on _EunoraFocusResultPageState {
  String _durationValue(Duration value) {
    final totalSeconds = (value.inMicroseconds / Duration.microsecondsPerSecond)
        .round()
        .clamp(0, 2147483647);
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    if (minutes == 0) return '$seconds s';
    return seconds == 0 ? '$minutes min' : '$minutes min $seconds s';
  }

  Widget _canvas() => LayoutBuilder(
    builder: (context, constraints) => _resultLayout(
      dockBanner:
          constraints.maxHeight >= 480 &&
          MediaQuery.textScalerOf(context).scale(15) <= 22,
    ),
  );

  Widget _resultLayout({required bool dockBanner}) {
    final result = widget.progress;
    final steps = result.plan.steps;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Volver a Inicio',
                onPressed: () => _selectTab(0),
                icon: Image.asset(
                  'assets/icons/actions/back.png',
                  width: 22,
                  height: 22,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      'Sesión finalizada',
                      style: _style(18, FontWeight.w600),
                    ),
                    Text(
                      'Reconoce tu avance.',
                      style: _style(
                        12,
                        FontWeight.w400,
                        color: _EunoraFocusResultPageState._secondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            key: const ValueKey('result_content_scroll'),
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _panel(
                  Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _stat(
                              'Bloques completados',
                              '${result.completedBlocks}',
                              'assets/icons/actions/check.png',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _stat(
                              'Tiempo de enfoque',
                              result.durationKnown
                                  ? _durationValue(result.focusDuration)
                                  : '—',
                              'assets/icons/features/clock.png',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Divider(height: 1),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Tiempo de descanso',
                              style: _style(13, FontWeight.w500),
                            ),
                          ),
                          Text(
                            result.durationKnown
                                ? _durationValue(result.restDuration)
                                : '—',
                            style: _style(14, FontWeight.w600),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tu progreso en este objetivo',
                        style: _style(14, FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Image.asset(
                            'assets/icons/features/goal.png',
                            width: 30,
                            height: 30,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  result.plan.title,
                                  style: _style(14, FontWeight.w500),
                                ),
                                if (steps.isNotEmpty)
                                  Text(
                                    '${result.completedSteps} de ${result.totalSteps} tareas',
                                    style: _style(12, FontWeight.w400),
                                  ),
                              ],
                            ),
                          ),
                          if (steps.isNotEmpty)
                            Text(
                              '${result.stepPercentage}%',
                              style: _style(
                                13,
                                FontWeight.w600,
                                color: _EunoraFocusResultPageState._green,
                              ),
                            ),
                        ],
                      ),
                      if (steps.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        LinearProgressIndicator(
                          value: result.stepFraction,
                          color: _EunoraFocusResultPageState._green,
                          backgroundColor: const Color(0xFFD7E4E0),
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '¿Qué lograste en esta sesión?',
                        style: _style(14, FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      if (steps.isEmpty)
                        Text(
                          'Esta sesión no tiene tareas asociadas.',
                          style: _style(
                            13,
                            FontWeight.w400,
                            color: _EunoraFocusResultPageState._secondary,
                          ),
                        )
                      else
                        for (final step in steps)
                          InkWell(
                            key: ValueKey('result_step_${step.id}'),
                            onTap: () => _toggleStep(step.id),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      step.title,
                                      style: _style(13, FontWeight.w400),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Semantics(
                                    checked: result.isStepCompleted(step.id),
                                    label: result.isStepCompleted(step.id)
                                        ? 'Marcar ${step.title} como pendiente'
                                        : 'Marcar ${step.title} como completada',
                                    child: SvgPicture.asset(
                                      '${_EunoraFocusResultPageState._assets}${result.isStepCompleted(step.id)
                                          ? 'resultado_tarea_completa.svg'
                                          : result.currentStepId == step.id
                                          ? 'resultado_tarea_en_progreso.svg'
                                          : 'resultado_tarea_pendiente.svg'}',
                                      width: 20,
                                      height: 20,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
                if (!dockBanner) _encouragementBanner(),
              ],
            ),
          ),
        ),
        if (dockBanner) _encouragementBanner(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: FilledButton(
            key: const ValueKey('result_finish'),
            style: FilledButton.styleFrom(
              backgroundColor: _EunoraFocusResultPageState._green,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            ),
            onPressed: _leaving || _dismissing ? null : () => _selectTab(0),
            child: const Text('Terminar por hoy', textAlign: TextAlign.center),
          ),
        ),
      ],
    );
  }

  Widget _encouragementBanner() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: ClipRRect(
      key: const ValueKey('result_encouragement_banner'),
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: Opacity(
              opacity: .35,
              child: Image.asset(
                'assets/images/banners/focus_results_banner.png',
                fit: BoxFit.cover,
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 96),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
              child: Center(
                child: Text(
                  'Cada paso cuenta. Hoy avanzaste en tu objetivo. Sigue así.',
                  textAlign: TextAlign.center,
                  style: _style(15, FontWeight.w500),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _stat(String label, String value, String asset) => Column(
    children: [
      Image.asset(
        asset,
        width: 28,
        height: 28,
        color: _EunoraFocusResultPageState._green,
        colorBlendMode: BlendMode.srcIn,
      ),
      const SizedBox(height: 6),
      Text(
        value,
        textAlign: TextAlign.center,
        style: _style(23, FontWeight.w600),
      ),
      Text(
        label,
        textAlign: TextAlign.center,
        style: _style(
          12,
          FontWeight.w500,
          color: _EunoraFocusResultPageState._secondary,
        ),
      ),
    ],
  );

  TextStyle _style(
    double size,
    FontWeight weight, {
    Color color = _EunoraFocusResultPageState._ink,
  }) => EunoraTypography.bodyStyle.copyWith(
    fontSize: size,
    fontWeight: weight,
    height: 1.2,
    color: color,
  );

  Widget _panel(Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: _EunoraFocusResultPageState._border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
}
