part of '../pages/prepare_focus_page.dart';

extension _PrepareFocusPageWidgets on _EunoraPrepareFocusPageState {
  Widget _canvas(FocusPreparation data) {
    final hasCustomDuration = _customDuration != null;
    // Cuando aparece Personalizado, la zona de duraciones crece 28 px.
    // Desplazamos todas las secciones que vienen después, incluidos los
    // botones y sus zonas táctiles. El lienzo crece para permitir scroll.
    final belowDurationShift = hasCustomDuration ? 28.0 : 0.0;
    final activity = _activity;
    final activityId = data.activity?.taskCompletionKey;
    bool taskDone(String stepId) =>
        activityId != null &&
        (widget.taskCompletionStore?.isCompleted(activityId, stepId) ?? false);
    final pendingSteps = data.steps
        .where((step) => !taskDone(step.id))
        .toList();
    final completedSteps = data.steps
        .where((step) => taskDone(step.id))
        .toList();
    final orderedSteps = [...pendingSteps, ...completedSteps];
    final pendingCount = pendingSteps.length;
    final completedCount = completedSteps.length;
    final pendingLabel = pendingCount == 1
        ? '1 pendiente'
        : '$pendingCount pendientes';
    final completedLabel = completedCount == 1
        ? '1 completada'
        : '$completedCount completadas';
    return Column(
      key: const ValueKey('prepare_adaptive_content'),
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 330 + belowDurationShift,
          child: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(
                  color: _EunoraPrepareFocusPageState._background,
                ),
              ),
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
                  color: const Color(0xFF19796F),
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
              _at(
                9,
                12,
                43,
                48,
                _tap(_back, label: 'Volver a Elegir actividad'),
              ),
              _text('Preparar enfoque', 62, 26, 18, FontWeight.w600),
              _text(
                'Vuelve a tu intención. Tú decides.',
                62,
                51,
                11,
                FontWeight.w400,
                color: _EunoraPrepareFocusPageState._secondary,
                width: 285,
              ),

              // Actividad u objetivo elegido en 02.1 (no fija en el widget).
              _at(19, 73, 320, 94, _panel()),
              _at(
                22,
                81,
                29,
                27,
                Image.asset(
                  'assets/icons/features/goal.png',
                  fit: BoxFit.contain,
                  color: _EunoraPrepareFocusPageState._green,
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
              _text(
                'Objetivo de esta sesión',
                53,
                88,
                11,
                FontWeight.w500,
                color: _EunoraPrepareFocusPageState._green,
                width: 210,
              ),
              _text(
                'Cambiar ›',
                276,
                88,
                11,
                FontWeight.w500,
                color: _EunoraPrepareFocusPageState._green,
              ),
              _at(
                267,
                75,
                72,
                40,
                _tap(_changeActivity, label: 'Cambiar objetivo'),
              ),
              _at(
                51,
                110,
                276,
                22,
                Tooltip(
                  message: data.title,
                  child: Text(
                    data.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _style(16, FontWeight.w600),
                  ),
                ),
              ),
              _text(
                activity == null
                    ? 'Sin actividad de agenda'
                    : FocusLabels.category(activity.category),
                55,
                136,
                11,
                FontWeight.w400,
                color: _EunoraPrepareFocusPageState._secondary,
                width: 255,
              ),

              // Los presets nunca cambian. La opción personalizada aparece debajo
              // únicamente después de guardar un tiempo a medida.
              _at(17, 176, 320, hasCustomDuration ? 156 : 128, _panel()),
              _text('Tiempo de sesión', 29, 188, 12, FontWeight.w600),
              _text(
                'Personalizar ›',
                253,
                188,
                11,
                FontWeight.w500,
                color: _EunoraPrepareFocusPageState._green,
              ),
              _at(
                240,
                177,
                98,
                32,
                _tap(_customizeDuration, label: 'Personalizar duración'),
              ),
              _durationRow('Clásico', top: 211),
              _durationRow('Equilibrado', top: 239),
              _durationRow('Profundo', top: 267),
              if (hasCustomDuration) _durationRow('Personalizado', top: 295),
            ],
          ),
        ),
        // Desde aquí las alturas reales de cada tarjeta determinan la siguiente.
        _belowDurationContent(
          data: data,
          pendingCount: pendingCount,
          pendingLabel: pendingLabel,
          completedLabel: completedLabel,
          orderedSteps: orderedSteps,
          taskDone: taskDone,
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _belowDurationContent({
    required FocusPreparation data,
    required int pendingCount,
    required String pendingLabel,
    required String completedLabel,
    required List<FocusStep> orderedSteps,
    required bool Function(String) taskDone,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // El texto de la recomendación puede ocupar más de una línea.
        if (_supportVisible)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 65),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          data.suggestedFocusMinutes == null ||
                                  data.suggestedBreakMinutes == null
                              ? 'Aún no hay suficiente historial para sugerir una duración'
                              : 'Sugerencia orientativa: ${data.suggestedFocusMinutes} min de enfoque + '
                                    '${data.suggestedBreakMinutes} min de descanso',
                          style: _style(13, FontWeight.w600),
                          softWrap: true,
                        ),
                        if (data.suggestionExplanation != null)
                          TextButton.icon(
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (context) => AlertDialog(
                                scrollable: true,
                                title: const Text('Sobre esta sugerencia'),
                                content: Text(
                                  '${data.suggestionSource == 'rules' ? 'Es una orientación basada en reglas. ' : ''}'
                                  '${data.suggestionExplanation}',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: const Text('Entendido'),
                                  ),
                                ],
                              ),
                            ),
                            icon: const Icon(Icons.info_outline, size: 16),
                            label: const Text('Cómo se calcula'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 50,
                    height: 49,
                    child: Image.asset(
                      'assets/images/ilustration/aura.png',
                      fit: BoxFit.contain,
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        if (_supportVisible && data.contextMessage != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Tu mensaje personal', style: _style(12, FontWeight.w600)),
                Text(data.contextMessage!, style: _style(12, FontWeight.w400)),
              ],
            ),
          ),
        // No hay divisores de ancho completo flotando sobre los módulos.
        // La tarjeta es una pieza autónoma y su altura se adapta al texto.
        if (widget.sessions == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 19),
            child: Semantics(
              label: 'Preferencia de desactivar notificaciones',
              toggled: _preferQuiet,
              child: Material(
                color: const Color(0x33667980),
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  key: const ValueKey('prepare_notifications_toggle'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: _toggleQuietPreference,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          Image.asset(
                            'assets/icons/features/notification.png',
                            width: 19,
                            height: 19,
                            fit: BoxFit.contain,
                            color: _EunoraPrepareFocusPageState._secondary,
                            colorBlendMode: BlendMode.srcIn,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '¿Desactivar notificaciones?',
                              softWrap: true,
                              style: _style(
                                11,
                                FontWeight.w400,
                                color: Colors.black,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 68,
                            height: 25,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: _preferQuiet
                                    ? const Color(0x9C667980)
                                    : const Color(0xFFCED9D7),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: AnimatedAlign(
                                alignment: _preferQuiet
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                duration: const Duration(milliseconds: 160),
                                child: SizedBox(
                                  width: 32,
                                  height: 23,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: _EunoraPrepareFocusPageState
                                          ._background,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: _preferQuiet
                                        ? const Icon(
                                            Icons.check,
                                            color: _EunoraPrepareFocusPageState
                                                ._green,
                                            size: 16,
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (widget.sessions != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Text(
              'No molestar se configura desde Android. Eunora no cambia el silencio de otras apps.',
              style: _style(11, FontWeight.w400),
            ),
          ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.only(left: 25, right: 14),
          child: Column(
            key: const ValueKey('prepare_tasks_section'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Tareas de tu objetivo', style: _style(12, FontWeight.w600)),
              const SizedBox(height: 2),
              if (data.steps.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 1),
                  child: Text(
                    pendingCount == 0
                        ? 'Todas las tareas completadas'
                        : '$pendingLabel · $completedLabel',
                    style: _style(
                      10,
                      FontWeight.w400,
                      color: _EunoraPrepareFocusPageState._secondary,
                    ),
                  ),
                )
              else
                const SizedBox(height: 12),
              const SizedBox(height: 9),
              Padding(
                padding: const EdgeInsets.only(left: 1),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: data.steps.isEmpty ? 0 : 100,
                  ),
                  child: data.steps.isEmpty
                      ? Align(
                          alignment: Alignment.topLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 5, left: 2),
                            child: Text(
                              'No hay tareas registradas para esta sesión.',
                              style: _style(
                                11,
                                FontWeight.w400,
                                color: _EunoraPrepareFocusPageState._secondary,
                              ),
                            ),
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (
                              var index = 0;
                              index < orderedSteps.length;
                              index++
                            )
                              _preparationStepRow(
                                orderedSteps[index],
                                index,
                                taskDone(orderedSteps[index].id),
                              ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 11),
        Padding(
          padding: const EdgeInsets.only(left: 4, right: 6),
          child: Container(
            key: const ValueKey('prepare_message_section'),
            constraints: const BoxConstraints(minHeight: 87),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              image: DecorationImage(
                image: const AssetImage(
                  'assets/images/banners/my_message_banner.png',
                ),
                fit: BoxFit.cover,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Mi mensaje', style: _style(11, FontWeight.w500)),
                  const SizedBox(height: 7),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          _message?.trim().isNotEmpty == true
                              ? '“$_message”'
                              : 'Aún no tienes un mensaje.',
                          style: _style(12, FontWeight.w400, height: 1.25),
                          softWrap: true,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Semantics(
                        button: true,
                        label: 'Editar mi mensaje',
                        child: Material(
                          color: _EunoraPrepareFocusPageState._background,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            onTap: _editMessage,
                            borderRadius: BorderRadius.circular(16),
                            child: SizedBox(
                              width: 68,
                              height: 36,
                              child: Center(
                                child: Text(
                                  'Editar ›',
                                  style: EunoraTypography.captionStyle.copyWith(
                                    fontWeight: FontWeight.w500,
                                    color: _EunoraPrepareFocusPageState._green,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 11),
        Padding(
          padding: const EdgeInsets.only(left: 4, right: 6),
          child: SizedBox(
            height: 54,
            child: Material(
              color: _EunoraPrepareFocusPageState._green,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                key: const ValueKey('prepare_start_focus'),
                onTap: _startFocus,
                child: Center(
                  child: Text(
                    'Iniciar enfoque',
                    style: _style(14, FontWeight.w600, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _preparationStepRow(FocusStep step, int index, bool completed) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 21,
              height: 21,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFBFEBDD),
                ),
                child: Center(
                  child: completed
                      ? const Icon(
                          Icons.check,
                          size: 14,
                          color: _EunoraPrepareFocusPageState._green,
                        )
                      : Text(
                          '${index + 1}',
                          style: _style(
                            10,
                            FontWeight.w700,
                            color: _EunoraPrepareFocusPageState._green,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Tooltip(
                message: step.title,
                child: Text(
                  step.title,
                  key: ValueKey('prepare_step_${step.id}'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style:
                      _style(
                        11,
                        FontWeight.w400,
                        color: completed
                            ? _EunoraPrepareFocusPageState._secondary
                            : _EunoraPrepareFocusPageState._ink,
                      ).copyWith(
                        decoration: completed
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _durationRow(String label, {required double top}) {
    final duration = label == 'Personalizado'
        ? _customDuration!
        : _presets[label]!;
    final focus = duration.$1;
    final rest = duration.$2;
    final active = label == _selectedPreset;

    return _at(
      23,
      top,
      313,
      26,
      Semantics(
        // Mantener una única etiqueta accesible estable para los tres presets.
        container: true,
        excludeSemantics: true,
        label: 'Duración $label',
        value: '$focus min de enfoque y $rest min de descanso',
        button: true,
        selected: active,
        onTap: () => _selectDuration(label),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _selectDuration(label),
            borderRadius: BorderRadius.circular(12),
            child: Row(
              children: [
                SizedBox(
                  width: 82,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 7),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _style(
                        label == 'Personalizado' ? 10 : 11,
                        FontWeight.w500,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Container(
                    height: 23,
                    decoration: BoxDecoration(
                      color: active
                          ? _EunoraPrepareFocusPageState._green
                          : _EunoraPrepareFocusPageState._soft,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Center(
                      child: Text(
                        '$focus min + $rest min de descanso',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _style(
                          11,
                          active ? FontWeight.w600 : FontWeight.w500,
                          color: active
                              ? Colors.white
                              : _EunoraPrepareFocusPageState._green,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _at(double x, double y, double w, double h, Widget child) =>
      Positioned(left: x, top: y, width: w, height: h, child: child);

  Widget _panel() => DecoratedBox(
    decoration: BoxDecoration(
      color: _EunoraPrepareFocusPageState._background,
      border: Border.all(color: _EunoraPrepareFocusPageState._border),
      borderRadius: BorderRadius.circular(16),
    ),
  );

  Widget _text(
    String value,
    double left,
    double top,
    double size,
    FontWeight weight, {
    Color color = _EunoraPrepareFocusPageState._ink,
    double? width,
  }) => Positioned(
    left: left,
    top: top,
    width: width,
    child: Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _style(size, weight, color: color),
    ),
  );

  TextStyle _style(
    double size,
    FontWeight weight, {
    Color color = _EunoraPrepareFocusPageState._ink,
    double height = 1.17,
  }) => EunoraTypography.bodyStyle.copyWith(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
  );

  Widget _tap(VoidCallback callback, {String? label}) => Semantics(
    label: label,
    button: true,
    child: Material(
      color: Colors.transparent,
      child: InkWell(onTap: callback),
    ),
  );
}
