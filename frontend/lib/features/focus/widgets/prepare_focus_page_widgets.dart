part of '../pages/prepare_focus_page.dart';

extension _PrepareFocusPageWidgets on _EunoraPrepareFocusPageState {
  Widget _canvas(FocusPreparation data) {
    final activityId = data.activity?.taskCompletionKey;
    bool done(String id) =>
        activityId != null &&
        (widget.taskCompletionStore?.isCompleted(activityId, id) ?? false);
    final pending = data.steps.where((step) => !done(step.id)).length;
    final completed = data.steps.length - pending;
    final steps = [
      ...data.steps.where((step) => !done(step.id)),
      ...data.steps.where((step) => done(step.id)),
    ];
    final suggestion = _suggestion();
    final compactHeader = MediaQuery.textScalerOf(context).scale(14) > 20;
    final content = Padding(
      key: const ValueKey('prepare_adaptive_content'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                label: 'Volver a Elegir actividad',
                button: true,
                excludeSemantics: true,
                onTap: _back,
                child: IconButton(
                  onPressed: _back,
                  icon: Image.asset(
                    'assets/icons/actions/back.png',
                    width: 22,
                    height: 22,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Preparar enfoque',
                      style: _style(
                        EunoraTypography.pageTitle,
                        FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Vuelve a tu intención. Tú decides.',
                      style: _style(
                        EunoraTypography.secondary,
                        FontWeight.w400,
                        color: _EunoraPrepareFocusPageState._secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Image.asset(
                      'assets/icons/features/goal.png',
                      width: 22,
                      height: 22,
                      color: _EunoraPrepareFocusPageState._green,
                      colorBlendMode: BlendMode.srcIn,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        _activity?.goalId != null
                            ? 'Objetivo de esta sesión'
                            : 'Actividad de esta sesión',
                        style: _style(
                          EunoraTypography.cardTitle,
                          FontWeight.w600,
                          color: _EunoraPrepareFocusPageState._green,
                        ),
                      ),
                    ),
                    if (!compactHeader)
                      _action('Cambiar ›', 'Cambiar objetivo', _changeActivity),
                  ],
                ),
                if (compactHeader)
                  Align(
                    alignment: Alignment.centerRight,
                    child: _action(
                      'Cambiar ›',
                      'Cambiar objetivo',
                      _changeActivity,
                    ),
                  ),
                Text(
                  data.title,
                  style: _style(EunoraTypography.sectionTitle, FontWeight.w600),
                ),
                if (_activity != null)
                  Text(
                    FocusLabels.category(_activity!.category),
                    style: _style(
                      EunoraTypography.secondary,
                      FontWeight.w400,
                      color: _EunoraPrepareFocusPageState._secondary,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Tiempo de sesión',
                        style: _style(
                          EunoraTypography.sectionTitle,
                          FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!compactHeader)
                      _action(
                        'Personalizar ›',
                        'Personalizar duración',
                        _customizeDuration,
                      ),
                  ],
                ),
                if (compactHeader)
                  Align(
                    alignment: Alignment.centerRight,
                    child: _action(
                      'Personalizar ›',
                      'Personalizar duración',
                      _customizeDuration,
                    ),
                  ),
                for (final label in _presets.keys) _durationRow(label),
                if (_customDuration != null) _durationRow('Personalizado'),
              ],
            ),
          ),
          if (suggestion != null) ...[const SizedBox(height: 10), suggestion],
          const SizedBox(height: 10),
          _panel(
            Column(
              key: const ValueKey('prepare_tasks_section'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Image.asset(
                      'assets/icons/features/task.png',
                      width: 22,
                      height: 22,
                      color: _EunoraPrepareFocusPageState._green,
                      colorBlendMode: BlendMode.srcIn,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Tareas de tu objetivo',
                        style: _style(
                          EunoraTypography.sectionTitle,
                          FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (steps.isEmpty)
                  Text(
                    'No hay tareas registradas para esta sesión.',
                    style: _style(
                      EunoraTypography.secondary,
                      FontWeight.w400,
                      color: _EunoraPrepareFocusPageState._secondary,
                    ),
                  )
                else ...[
                  Text(
                    pending == 0
                        ? 'Todas las tareas completadas'
                        : '$pending ${pending == 1 ? 'pendiente' : 'pendientes'} · $completed ${completed == 1 ? 'completada' : 'completadas'}',
                    style: _style(
                      EunoraTypography.secondary,
                      FontWeight.w400,
                      color: _EunoraPrepareFocusPageState._secondary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  for (var i = 0; i < steps.length; i++) ...[
                    if (i > 0)
                      const Divider(
                        height: 1,
                        thickness: 1,
                        color: _EunoraPrepareFocusPageState._border,
                      ),
                    _preparationStepRow(steps[i], i, done(steps[i].id)),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
    final footer = _preparationFooter();
    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
        // Con poco espacio o letra ampliada, todas las acciones siguen
        // accesibles sin reducir artificialmente la escala del texto.
        final scrollAll = constraints.maxHeight < 480 || largeText;
        Widget scroll(Widget child) => SingleChildScrollView(
          key: const ValueKey('focus_intrinsic_scroll'),
          physics: const ClampingScrollPhysics(),
          child: child,
        );
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: scrollAll
                ? scroll(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [content, footer],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: scroll(content)),
                      footer,
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _preparationFooter() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          key: const ValueKey('prepare_message_section'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Mi mensaje · Opcional',
              style: _style(EunoraTypography.cardTitle, FontWeight.w600),
            ),
            const SizedBox(height: 6),
            GoalSupportMessageCard(
              key: const ValueKey('prepare_message_field'),
              text: _message == null ? null : '“$_message”',
              onTap: _editingMessage || _starting ? null : _editMessage,
            ),
          ],
        ),
        const SizedBox(height: 14),
        FilledButton(
          key: const ValueKey('prepare_start_focus'),
          onPressed:
              _loading || _refreshing || _error || _starting || _editingMessage
              ? null
              : _startFocus,
          style: FilledButton.styleFrom(
            backgroundColor: _EunoraPrepareFocusPageState._green,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: Text(
            _starting ? 'Iniciando…' : 'Iniciar enfoque',
            style: _style(
              EunoraTypography.body,
              FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ],
    ),
  );

  Widget? _suggestion() {
    final support = _supportData;
    final showSupport = _supportVisible && support != null;
    final hasDuration =
        support?.suggestedFocusMinutes != null &&
        support?.suggestedBreakMinutes != null;
    final hasContext = support?.contextMessage?.trim().isNotEmpty == true;
    if (!_error &&
        !(_refreshing && _foreground) &&
        !(showSupport && (hasDuration || hasContext))) {
      return null;
    }
    return Column(
      key: const ValueKey('prepare_suggestion_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error) ...[
          const Text(
            'No pudimos actualizar la preparación. Tus elecciones se conservan.',
            textAlign: TextAlign.center,
          ),
          TextButton(onPressed: _load, child: const Text('Reintentar')),
        ] else if (_refreshing && _foreground)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: EunoraLoadingIndicator(label: 'Actualizando sugerencia…'),
          )
        else if (_supportVisible && support != null) ...[
          if (hasDuration)
            Flex(
              direction: MediaQuery.textScalerOf(context).scale(14) > 20
                  ? Axis.vertical
                  : Axis.horizontal,
              children: [
                Flexible(
                  flex: MediaQuery.textScalerOf(context).scale(14) > 20 ? 0 : 1,
                  child: Column(
                    children: [
                      Text(
                        'Eunora te sugiere',
                        textAlign: TextAlign.center,
                        style: _style(
                          EunoraTypography.cardTitle,
                          FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Sugerencia orientativa: ${support.suggestedFocusMinutes} min de enfoque + ${support.suggestedBreakMinutes} min de descanso',
                        textAlign: TextAlign.center,
                        style: _style(
                          EunoraTypography.secondary,
                          FontWeight.w600,
                        ),
                      ),
                      if (support.suggestionExplanation != null)
                        TextButton(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (context) => AlertDialog(
                              scrollable: true,
                              title: const Text('Sobre esta sugerencia'),
                              content: Text(
                                '${support.suggestionSource == 'rules' ? 'Es una orientación basada en reglas. ' : ''}${support.suggestionExplanation}',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('Entendido'),
                                ),
                              ],
                            ),
                          ),
                          child: const Text('Cómo se calcula'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Image.asset(
                  'assets/images/ilustration/aura.png',
                  width: 43,
                  height: 43,
                ),
              ],
            ),
          if (hasContext) ...[
            if (hasDuration) const SizedBox(height: 4),
            Text(
              'Tu mensaje personal',
              style: _style(EunoraTypography.secondary, FontWeight.w600),
            ),
            Text(
              support.contextMessage!,
              style: _style(EunoraTypography.secondary, FontWeight.w400),
            ),
          ],
        ],
      ],
    );
  }

  Widget _panel(Widget child) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: _EunoraPrepareFocusPageState._background,
      border: Border.all(color: _EunoraPrepareFocusPageState._border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );

  Widget _action(String text, String label, VoidCallback callback) => Semantics(
    label: label,
    button: true,
    excludeSemantics: true,
    onTap: callback,
    child: TextButton(
      onPressed: callback,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        text,
        style: _style(
          EunoraTypography.secondary,
          FontWeight.w600,
          color: _EunoraPrepareFocusPageState._green,
        ),
      ),
    ),
  );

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
                            EunoraTypography.caption,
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
                        EunoraTypography.body,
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

  Widget _durationRow(String label) {
    final duration = label == 'Personalizado'
        ? _customDuration!
        : _presets[label]!;
    final focus = duration.$1;
    final rest = duration.$2;
    final active = label == _selectedPreset;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'Duración $label',
      value: '$focus min de enfoque y $rest min de descanso',
      button: true,
      selected: active,
      onTap: () => _selectDuration(label),
      child: InkWell(
        onTap: () => _selectDuration(label),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Text(
                  label,
                  style: _style(EunoraTypography.secondary, FontWeight.w500),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? _EunoraPrepareFocusPageState._green
                        : _EunoraPrepareFocusPageState._soft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '$focus min + $rest min de descanso',
                    textAlign: TextAlign.center,
                    style: _style(
                      EunoraTypography.secondary,
                      active ? FontWeight.w600 : FontWeight.w500,
                      color: active
                          ? Colors.white
                          : _EunoraPrepareFocusPageState._green,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  TextStyle _style(
    double size,
    FontWeight weight, {
    Color color = _EunoraPrepareFocusPageState._ink,
    double height = 1.25,
  }) => EunoraTypography.bodyStyle.copyWith(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
  );
}
