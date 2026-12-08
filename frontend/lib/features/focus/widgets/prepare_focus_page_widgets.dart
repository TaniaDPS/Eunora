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
          const SizedBox(height: 10),
          _preparationFooter(messageOnly: true),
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

  Widget _preparationFooter({bool messageOnly = false}) => Padding(
    padding: messageOnly
        ? EdgeInsets.zero
        : const EdgeInsets.fromLTRB(18, 8, 18, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (messageOnly)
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
        if (!messageOnly)
          FilledButton(
            key: const ValueKey('prepare_start_focus'),
            onPressed:
                _loading ||
                    _refreshing ||
                    _error ||
                    _starting ||
                    _editingMessage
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
    if (_error) {
      return Column(
        children: [
          const Text(
            'No pudimos actualizar la sugerencia. Puedes elegir tus tiempos.',
            textAlign: TextAlign.center,
          ),
          TextButton(onPressed: _load, child: const Text('Reintentar')),
        ],
      );
    }
    if (_refreshing && _foreground && _supportData == null) {
      return const EunoraLoadingIndicator(label: 'Actualizando sugerencia…');
    }

    final support = _supportData;
    if (!_supportVisible || support == null) return null;
    final focus = support.suggestedFocusMinutes;
    final rest = support.suggestedBreakMinutes;
    final contextMessage = support.contextMessage?.trim();
    if ((focus == null || rest == null) &&
        (contextMessage == null || contextMessage.isEmpty)) {
      return null;
    }

    return Container(
      key: const ValueKey('prepare_suggestion_section'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F0FC),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2D9F3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Image.asset(
                'assets/images/ilustration/aura.png',
                width: 38,
                height: 38,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Eunora te sugiere',
                  style: _style(EunoraTypography.cardTitle, FontWeight.w600),
                ),
              ),
            ],
          ),
          if (focus != null && rest != null) ...[
            const SizedBox(height: 12),
            Text(
              '$focus min de enfoque · $rest min de descanso',
              style: _style(15, FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Una orientación basada en tus sesiones recientes. '
              'Tú eliges el tiempo que necesitas hoy.',
              style: _style(
                13,
                FontWeight.w400,
                color: _EunoraPrepareFocusPageState._secondary,
              ).copyWith(height: 1.4),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _starting || _editingMessage
                  ? null
                  : () => _useSuggestedDuration(focus, rest),
              child: const Text('Usar sugerencia'),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    scrollable: true,
                    backgroundColor: const Color(0xFFFAF7FF),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    title: const Text('¿Por qué este tiempo?'),
                    content: const Text(
                      'Eunora revisa tus sesiones completas de las últimas '
                      'dos semanas y cuánto tiempo pudiste mantener el enfoque '
                      'sin una pausa.\n\n'
                      'Con al menos tres sesiones en dos días distintos, '
                      'propone un tiempo de enfoque y un descanso breve.\n\n'
                      'Es una referencia, no una meta que debas cumplir. '
                      'Puedes elegir otros tiempos arriba; esta sugerencia '
                      'no cambia tu selección.',
                      style: TextStyle(height: 1.5),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Entendido'),
                      ),
                    ],
                  ),
                ),
                child: const Text('¿Por qué este tiempo?'),
              ),
            ),
          ],
          if (contextMessage != null && contextMessage.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              contextMessage,
              style: _style(
                13,
                FontWeight.w400,
                color: _EunoraPrepareFocusPageState._secondary,
              ).copyWith(height: 1.4),
            ),
          ],
        ],
      ),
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
    final durationLabel = '$focus min +\n$rest min de descanso';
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
                    durationLabel,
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
