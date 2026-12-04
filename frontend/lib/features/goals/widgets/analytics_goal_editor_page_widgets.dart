part of '../pages/analytics_goal_editor_page.dart';

extension _GoalEditorPageWidgets on _EditorState {
  Widget _header() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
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
                          widget.goal == null ? 'Nuevo objetivo' : 'Editar objetivo',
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
      const SizedBox(height: 7),
      _field(
        _title,
        'Ej. Terminar un informe',
        key: const ValueKey('goal_title_field'),
      ),
      const SizedBox(height: 12),
      _label('¿A qué área pertenece tu objetivo?'),
      const SizedBox(height: 7),
      _choiceGrid(
        [
          for (final c in GoalCategory.values)
            _chip(
              key: ValueKey('goal_category_${c.name}'),
              text: switch (c) {
                GoalCategory.wellbeing => 'Bienestar',
                GoalCategory.study => 'Estudio',
                GoalCategory.personal => 'Personal',
                GoalCategory.work => 'Trabajo',
                GoalCategory.other => 'Otro',
              },
              color: switch (c) {
                GoalCategory.wellbeing => EunoraTokens.purple100,
                GoalCategory.study => EunoraTokens.blue100,
                GoalCategory.personal => EunoraTokens.pink100,
                GoalCategory.work => EunoraTokens.amber100,
                GoalCategory.other => EunoraTokens.neutral100,
              },
              selected: _category == c,
              onTap: () => _selectCategory(c),
            ),
        ],
      ),
      const SizedBox(height: 16),
      _label('Plazo del objetivo'),
      const SizedBox(height: 8),
      _deadlineChoices(),
      if (_duration == GoalDuration.date && _date != null) ...[
        const SizedBox(height: 6),
        Text(
          'Fecha objetivo: ${_date!.day}/${_date!.month}/${_date!.year}',
          style: _t(12, color: _EditorState._muted),
        ),
      ],
      const SizedBox(height: 7),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFEEE9FF),
          borderRadius: BorderRadius.circular(17),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Image.asset(
              'assets/icons/features/info.png',
              width: 20,
              height: 20,
              color: _EditorState._purple,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                switch (_duration) {
                  GoalDuration.thisWeek =>
                    'Esta semana es tu referencia para alcanzar el objetivo.',
                  GoalDuration.thisMonth =>
                    'Este mes es tu referencia para alcanzar el objetivo.',
                  GoalDuration.date =>
                    'Elige el día en que te gustaría alcanzar el objetivo.',
                  GoalDuration.noDate =>
                    'Quieres alcanzar un resultado, pero sin una fecha límite.',
                  GoalDuration.continuous =>
                    'Un objetivo continuo no tiene fecha final; puedes mantenerlo en el tiempo.',
                },
                key: const ValueKey('goal_deadline_explanation'),
                style: _t(12),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 17),
      _label('Tareas para lograrlo · Opcional'),
      Text(
        'Divide tu objetivo en acciones concretas.',
        style: _t(9, color: _EditorState._muted),
      ),
      const SizedBox(height: 8),
      for (var i = 0; i < _steps.length; i++) ...[
        _stepRow(_steps[i], i),
        const SizedBox(height: 7),
      ],
      _wideButton(
        'Agregar tarea',
        key: const ValueKey('goal_add_step'),
        onTap: _addStep,
        bg: const Color(0xFFF0FBF8),
        border: const Color(0xFF9ADAC8),
      ),
      const SizedBox(height: 17),
      _label('Mensaje de apoyo · Opcional'),
      Text(
        'Escribe una frase que te acompañe mientras avanzas.',
        style: _t(9, color: _EditorState._muted),
      ),
      const SizedBox(height: 7),
      _field(
        _message,
        'Avanzar con calma, no con perfección',
        key: const ValueKey('goal_message_field'),
      ),
      const SizedBox(height: 18),
      if (widget.goal != null)
        SwitchListTile(
          key: const ValueKey('goal_completed'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            'Objetivo completado',
            style: EunoraTypography.bodyStyle.copyWith(color: _EditorState._ink),
          ),
          subtitle: Text(
            'Actívalo cuando decidas finalizar este objetivo.',
            style: EunoraTypography.captionStyle.copyWith(
              color: _EditorState._muted,
            ),
          ),
          value: _completed,
          onChanged: _busy ? null : _setCompleted,
        ),
      FilledButton(
        key: const ValueKey('goal_save'),
        onPressed: _busy ? null : _save,
        style: FilledButton.styleFrom(
          backgroundColor: _EditorState._purple,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
        child: Text(
          _busy ? 'Guardando...' : 'Guardar objetivo',
          style: _t(15, weight: FontWeight.w600, color: Colors.white),
        ),
      ),
      if (widget.goal != null) ...[
        const SizedBox(height: 6),
        TextButton(
          key: const ValueKey('goal_delete'),
          onPressed: _busy ? null : _delete,
          child: Text(
            'Archivar objetivo',
            style: EunoraTypography.bodyStyle.copyWith(
              color: Color(0xFFB6538F),
            ),
          ),
        ),
      ],
    ],
  );

  Widget _choiceGrid(List<Widget> choices) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(14) > 18
          ? 2
          : 3;
      const spacing = 8.0;
      final width = ((constraints.maxWidth - spacing * (columns - 1)) /
              columns)
          .floorToDouble();
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final choice in choices) SizedBox(width: width, child: choice),
        ],
      );
    },
  );

  Widget _deadlineChoices() => _choiceGrid([
    for (final duration in GoalDuration.values)
      _chip(
        key: ValueKey('goal_duration_${duration.name}'),
        text: switch (duration) {
          GoalDuration.thisWeek => 'Esta semana',
          GoalDuration.thisMonth => 'Este mes',
          GoalDuration.date => 'Elegir fecha',
          GoalDuration.noDate => 'Sin fecha',
          GoalDuration.continuous => 'Continuo',
        },
        color: _duration == duration ? EunoraTokens.blue100 : Colors.white,
        selected: _duration == duration,
        minHeight: 44,
        onTap: duration == GoalDuration.date
            ? _pickDate
            : () => _selectDuration(duration),
      ),
  ]);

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
            vertical: 13,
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
  Widget _chip({
    required Key key,
    required String text,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
    double minHeight = 36,
  }) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(50),
        side: BorderSide(
          color: selected ? EunoraTokens.purple400 : EunoraTokens.border,
        ),
      ),
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(50),
        child: Container(
          constraints: BoxConstraints(minHeight: minHeight),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(
                  Icons.check_rounded,
                  size: 13,
                  color: EunoraTokens.purple700,
                ),
                const SizedBox(width: 3),
              ],
              Flexible(
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: _t(
                    11,
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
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
