part of '../pages/analytics_goal_editor_page.dart';

extension _GoalEditorPageWidgets on _EditorState {
  Widget _header() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 28,
              height: 36,
              child: InkWell(
                key: const ValueKey('goal_editor_back'),
                onTap: () => Navigator.of(context).maybePop(),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Image.asset(
                    'assets/icons/actions/back.png',
                    width: 22,
                    height: 22,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 17),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.goal == null
                              ? 'Nuevo objetivo'
                              : 'Editar objetivo',
                          style: EunoraTypography.pageTitleStyle.copyWith(
                            color: _EditorState._ink,
                          ),
                        ),
                      ),
                      OrganizationConceptsHelp(
                        isCreating: widget.goal == null,
                        compact: true,
                      ),
                    ],
                  ),
                  Text(
                    'Define un resultado que quieras alcanzar',
                    style: EunoraTypography.secondaryStyle.copyWith(
                      color: _EditorState._muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _body() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _label('¿Qué quieres lograr?'),
      const SizedBox(height: 4),
      _field(
        _title,
        'Ej. Terminar un informe',
        key: const ValueKey('goal_title_field'),
      ),
      const SizedBox(height: 8),
      _label('¿A qué área pertenece tu objetivo?'),
      const SizedBox(height: 4),
      _categorySelector(),
      const SizedBox(height: 10),
      _label('Plazo del objetivo'),
      const SizedBox(height: 4),
      _durationSelector(),
      const SizedBox(height: 4),
      Text(
        _durationExplanation(_duration),
        key: const ValueKey('goal_deadline_explanation'),
        style: _t(12, color: _EditorState._muted),
      ),
      const SizedBox(height: 10),
      _label('Tareas para lograrlo · Opcional'),
      Text(
        'Divide tu objetivo en acciones concretas.',
        style: _t(9, color: _EditorState._muted),
      ),
      const SizedBox(height: 5),
      for (var i = 0; i < _steps.length; i++) ...[
        _stepRow(_steps[i], i),
        const SizedBox(height: 4),
      ],
      _wideButton(
        'Agregar tarea',
        key: const ValueKey('goal_add_step'),
        onTap: _addStep,
        bg: const Color(0xFFF0FBF8),
        border: const Color(0xFF9ADAC8),
      ),
      const SizedBox(height: 10),
      const Divider(height: 1, color: EunoraTokens.border),
      const SizedBox(height: 8),
      _label('Mensaje de apoyo · Opcional'),
      const SizedBox(height: 3),
      Text(
        'Toca el mensaje para elegir o cambiarlo.',
        style: _t(12, color: _EditorState._muted),
      ),
      const SizedBox(height: 8),
      GoalSupportMessageCard(
        key: const ValueKey('goal_message_field'),
        text: _supportMessage,
        onTap: _busy ? null : _pickSupportMessage,
      ),
    ],
  );

  Widget _footer() => ColoredBox(
    color: const Color(0xFFF7FAF9),
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
          child: Column(
            key: const ValueKey('goal_editor_footer'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                key: const ValueKey('goal_save'),
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: _EditorState._purple,
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  _busy ? 'Guardando...' : 'Guardar objetivo',
                  style: _t(15, weight: FontWeight.w600, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  String _durationLabel(GoalDuration duration) => switch (duration) {
    GoalDuration.thisWeek => 'Esta semana',
    GoalDuration.thisMonth => 'Este mes',
    GoalDuration.date => 'Elegir fecha',
    GoalDuration.noDate => 'Sin fecha',
    GoalDuration.continuous => 'Continuo',
  };

  String _durationExplanation(GoalDuration duration) => switch (duration) {
    GoalDuration.thisWeek => 'Alcanza tu objetivo durante esta semana.',
    GoalDuration.thisMonth => 'Alcanza tu objetivo durante este mes.',
    GoalDuration.date => 'Define el día en que quieres alcanzar tu objetivo.',
    GoalDuration.noDate => 'Alcanza un resultado sin una fecha límite.',
    GoalDuration.continuous =>
      'No tiene fecha final; puedes mantenerlo en el tiempo.',
  };

  Widget _durationIcon(GoalDuration duration) => Image.asset(
    switch (duration) {
      GoalDuration.noDate => 'assets/icons/features/clock.png',
      GoalDuration.continuous => 'assets/icons/decorative/infinity.png',
      _ => 'assets/icons/navigation/calendar.png',
    },
    width: 20,
    height: 20,
    color: EunoraTokens.purple600,
  );

  Widget _categorySelector() => EunoraCategorySelector(
    key: const ValueKey('goal_category_selector'),
    category: _category,
    onTap: _busy ? null : _pickCategory,
  );

  Widget _durationSelector() => EunoraCompactSelector(
    key: const ValueKey('goal_duration_selector'),
    label: _duration == GoalDuration.date && _date != null
        ? '${_date!.day}/${_date!.month}/${_date!.year}'
        : _durationLabel(_duration),
    icon: _durationIcon(_duration),
    background: Colors.white,
    tone: EunoraTokens.purple600,
    onTap: _busy ? null : _pickDuration,
  );

  Widget _durationOption(
    GoalDuration duration, {
    required VoidCallback onTap,
  }) => EunoraCompactSelector(
    key: ValueKey('goal_duration_${duration.name}'),
    label: _durationLabel(duration),
    icon: _durationIcon(duration),
    background: _duration == duration
        ? EunoraTokens.purple100
        : EunoraTokens.purple50,
    tone: EunoraTokens.purple600,
    selected: _duration == duration,
    onTap: onTap,
  );

  Widget _label(String text) => Text(
    text,
    style: EunoraTypography.cardTitleStyle.copyWith(color: _EditorState._ink),
  );
  Widget _field(TextEditingController controller, String hint, {Key? key}) =>
      TextField(
        key: key,
        controller: controller,
        maxLines: 1,
        style: _t(13),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: _t(12, color: _EditorState._muted),
          suffixIcon: const Icon(
            Icons.edit_outlined,
            color: _EditorState._purple,
            size: 20,
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 10,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _EditorState._border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _EditorState._purple),
          ),
        ),
      );
  Widget _stepRow(_EditableStep step, int index) => Container(
    key: ValueKey('goal_step_${step.id}'),
    constraints: const BoxConstraints(minHeight: 41),
    padding: const EdgeInsets.only(left: 7, right: 2),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _EditorState._border),
    ),
    child: Row(
      children: [
        Checkbox(
          key: ValueKey('goal_step_check_${step.id}'),
          value: step.done,
          onChanged: (v) => _setStepDone(step, v ?? false),
          activeColor: const Color(0xFF176B66),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
        Expanded(
          child: TextField(
            key: ValueKey('goal_step_input_${step.id}'),
            controller: step.text,
            style: _t(12),
            decoration: const InputDecoration(
              border: InputBorder.none,
              hintText: 'Ej. Redactar la introducción',
            ),
          ),
        ),
        IconButton(
          key: ValueKey('goal_step_remove_${step.id}'),
          tooltip: 'Eliminar tarea',
          icon: const Icon(Icons.close, size: 17, color: _EditorState._muted),
          onPressed: () => _removeStep(index),
        ),
      ],
    ),
  );
  Widget _wideButton(
    String text, {
    required Key key,
    required VoidCallback onTap,
    required Color bg,
    required Color border,
  }) => Material(
    color: bg,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: border),
    ),
    child: InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 41,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.add, size: 19, color: Color(0xFF176B66)),
              const SizedBox(width: 7),
              Flexible(child: Text(text, style: _t(12))),
            ],
          ),
        ),
      ),
    ),
  );
}
