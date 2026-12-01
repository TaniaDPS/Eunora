part of '../pages/focus_result_page.dart';

extension _FocusResultPageWidgets on _EunoraFocusResultPageState {
  Widget _canvas() {
    final result = widget.progress;
    final plan = result.plan;
    final steps = plan.steps;
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        _at(
          17,
          26,
          22,
          22,

          Image.asset(
            'assets/icons/actions/back.png',
            fit: BoxFit.contain,
            color: _EunoraFocusResultPageState._green,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _at(6, 9, 46, 51, _tap(() => _selectTab(1), 'Volver a Enfoque')),
        _text('Sesión finalizada', 62, 26, 18, FontWeight.w600, width: 280),
        _text(
          'Reconoce tu avance.',
          62,
          49,
          11,
          FontWeight.w400,
          color: _EunoraFocusResultPageState._secondary,
          width: 280,
        ),

        // Estadísticas REALES del ciclo local: nunca usa "2" ni "60" fijos.
        _at(19, 82, 320, 110, _panel()),
        _at(179, 82, 1, 110, const ColoredBox(color: Color(0xFFD7E4E0))),
        _at(
          28,
          107,
          58,
          58,
          SvgPicture.asset(
            '${_EunoraFocusResultPageState._assets}resultado_circulo_verde.svg',
            fit: BoxFit.contain,
          ),
        ),
        _at(
          188,
          107,
          58,
          58,
          SvgPicture.asset(
            '${_EunoraFocusResultPageState._assets}resultado_circulo_azul.svg',
            fit: BoxFit.contain,
          ),
        ),
        _at(
          41,
          124,
          34,
          27,
          Image.asset(
            'assets/icons/actions/check.png',
            fit: BoxFit.contain,
            color: _EunoraFocusResultPageState._green,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _at(
          200,
          120,
          36,
          35,
          Image.asset(
            'assets/icons/features/clock.png',
            fit: BoxFit.contain,
            color: const Color(0xFF6497C0),
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _text(
          '${result.completedBlocks}',
          100,
          103,
          32,
          FontWeight.w500,
          width: 75,
          color: Colors.black,
        ),
        _at(
          100,
          140,
          74,
          33,
          Text(
            'bloques\ncompletados',
            style: _style(
              11,
              FontWeight.w500,
              color: _EunoraFocusResultPageState._secondary,
            ),
          ),
        ),
        _text(
          result.durationKnown ? '${result.focusMinutes}' : '—',
          258,
          103,
          32,
          FontWeight.w500,
          width: 68,
          color: Colors.black,
        ),
        _at(
          260,
          140,
          70,
          33,
          Text(
            'min de\nenfoque',
            style: _style(
              11,
              FontWeight.w500,
              color: _EunoraFocusResultPageState._secondary,
            ),
          ),
        ),

        _at(19, 205, 320, 96, _panel()),
        _text(
          'Progreso acumulado del objetivo',
          32,
          213,
          13,
          FontWeight.w600,
          width: 290,
        ),
        _at(
          25,
          233,
          40,
          38,
          Image.asset(
            'assets/icons/features/goal.png',
            fit: BoxFit.contain,
            color: _EunoraFocusResultPageState._green,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        _text(plan.title, 77, 238, 13, FontWeight.w500, width: 190),
        _text(
          steps.isEmpty
              ? 'Sin tareas registradas'
              : '${result.completedSteps} de ${result.totalSteps} tareas',
          77,
          257,
          11,
          FontWeight.w500,
          width: 190,
          color: const Color(0xFF929FA5),
        ),
        if (steps.isNotEmpty) ...[
          _at(
            280,
            247,
            47,
            25,
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFBFEBDD),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(
                  '${result.stepPercentage}%',
                  style: _style(
                    13,
                    FontWeight.w500,
                    color: const Color(0xFF2E9F83),
                  ),
                ),
              ),
            ),
          ),
          _at(
            77,
            276,
            250,
            12,
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xD4D7E4E0),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          if (result.stepFraction > 0)
            _at(
              77,
              276,
              250 * result.stepFraction,
              12,
              DecoratedBox(
                decoration: BoxDecoration(
                  color: _EunoraFocusResultPageState._green,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
        ],

        _at(19, 314, 320, 158, _panel()),
        _text(
          'Estado de las tareas del objetivo',
          32,
          327,
          13,
          FontWeight.w600,
          width: 290,
        ),
        _at(
          31,
          351,
          288,
          111,
          steps.isEmpty
              ? Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Text(
                      'Esta sesión no tiene tareas asociadas.',
                      style: _style(
                        12,
                        FontWeight.w400,
                        color: _EunoraFocusResultPageState._secondary,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  physics: const ClampingScrollPhysics(),
                  padding: EdgeInsets.zero,
                  itemCount: steps.length,
                  itemBuilder: (context, index) {
                    final step = steps[index];
                    final checked = result.isStepCompleted(step.id);
                    final next = !checked && result.currentStepId == step.id;
                    final statusIcon = checked
                        ? 'resultado_tarea_completa.svg'
                        : next
                        ? 'resultado_tarea_en_progreso.svg'
                        : 'resultado_tarea_pendiente.svg';
                    return SizedBox(
                      height: 28,
                      child: InkWell(
                        key: ValueKey('result_step_${step.id}'),
                        onTap: () => _toggleStep(step.id),
                        child: Row(
                          children: [
                            Expanded(
                              child: Tooltip(
                                message: step.title,
                                child: Text(
                                  step.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _style(12, FontWeight.w400),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Semantics(
                              label: checked
                                  ? 'Marcar ${step.title} como pendiente'
                                  : 'Marcar ${step.title} como completada',
                              checked: checked,
                              child: SvgPicture.asset(
                                '${_EunoraFocusResultPageState._assets}$statusIcon',
                                width: 18,
                                height: 18,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),

        _at(
          19,
          487,
          320,
          121,
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Opacity(
              opacity: .35,
              child: Image.asset(
                'assets/images/banners/focus_results_banner.png',
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
        _at(
          62,
          518,
          234,
          59,
          Center(
            child: Text(
              'Cada paso cuenta. Hoy avanzaste en tu objetivo. Sigue así.',
              textAlign: TextAlign.center,
              style: _style(
                16,
                FontWeight.w600,
                color: _EunoraFocusResultPageState._ink,
              ),
            ),
          ),
        ),

        _at(
          17,
          625,
          324,
          44,
          Material(
            color: _EunoraFocusResultPageState._green,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              key: const ValueKey('result_finish'),
              onTap: () => _selectTab(1),
              borderRadius: BorderRadius.circular(16),
              child: Center(
                child: Text(
                  'Terminar por hoy',
                  style: _style(14, FontWeight.w600, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
        _at(
          17,
          677,
          324,
          44,
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: _EunoraFocusResultPageState._green),
            ),
            child: InkWell(
              key: const ValueKey('result_continue'),
              onTap: _continue,
              borderRadius: BorderRadius.circular(16),
              child: Center(
                child: Text(
                  'Continuar con otro bloque',
                  style: _style(
                    14,
                    FontWeight.w600,
                    color: _EunoraFocusResultPageState._green,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _at(double x, double y, double w, double h, Widget child) =>
      Positioned(left: x, top: y, width: w, height: h, child: child);

  Widget _text(
    String text,
    double x,
    double y,
    double size,
    FontWeight weight, {
    double? width,
    Color color = _EunoraFocusResultPageState._ink,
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
    Color color = _EunoraFocusResultPageState._ink,
  }) => EunoraTypography.bodyStyle.copyWith(
    fontSize: size,
    fontWeight: weight,
    height: 1.16,
    color: color,
  );

  Widget _panel() => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: _EunoraFocusResultPageState._border),
      borderRadius: BorderRadius.circular(16),
    ),
  );

  Widget _tap(VoidCallback callback, String label) => Semantics(
    label: label,
    button: true,
    child: Material(
      color: Colors.transparent,
      child: InkWell(onTap: callback),
    ),
  );
}
