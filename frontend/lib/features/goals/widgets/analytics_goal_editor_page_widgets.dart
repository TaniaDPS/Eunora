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
                  Text(
                    widget.goal == null ? 'Nuevo objetivo' : 'Editar objetivo',
                    style: EunoraTypography.pageTitleStyle.copyWith(
                      color: _EditorState._ink,
                    ),
                  ),
                  Text(
                    'Agrega algo que quieras cuidar hoy',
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
      _label('¿Qué quieres hacer?'),
      const SizedBox(height: 7),
      _field(
        _title,
        'Trabajo proyecto',
        key: const ValueKey('goal_title_field'),
      ),
      const SizedBox(height: 12),
      _label('¿Qué tipo de actividad es?'),
      const SizedBox(height: 7),
      Wrap(
        spacing: 7,
        runSpacing: 7,
        children: [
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
                GoalCategory.wellbeing => const Color(0xFFEEE9FF),
                GoalCategory.study => const Color(0xFFE7F0FC),
                GoalCategory.personal => const Color(0xFFFCEAF5),
                GoalCategory.work => const Color(0xFFDDF4EC),
                GoalCategory.other => const Color(0xFFF1F4F6),
              },
              selected: _category == c,
              onTap: () => _selectCategory(c),
            ),
        ],
      ),
      const SizedBox(height: 16),
      _label('Duración'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final d in GoalDuration.values)
            SizedBox(
              width: 60,
              height: 48,
              child: Material(
                color: _duration == d ? const Color(0xFFE7F0FC) : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                  side: BorderSide(
                    color: _duration == d
                        ? const Color(0xFFA9C8F2)
                        : _EditorState._border,
                  ),
                ),
                child: InkWell(
                  key: ValueKey('goal_duration_${d.name}'),
                  onTap: d == GoalDuration.date
                      ? _pickDate
                      : () => _selectDuration(d),
                  borderRadius: BorderRadius.circular(13),
                  child: Center(
                    child: Text(
                      switch (d) {
                        GoalDuration.thisWeek => 'Esta\nsemana',
                        GoalDuration.thisMonth => 'Este\nmes',
                        GoalDuration.date => 'Elegir\nfecha',
                        GoalDuration.noDate => 'Sin\nfecha',
                        GoalDuration.continuous => 'Continuo',
                      },
                      textAlign: TextAlign.center,
                      style: _t(
                        11,
                        weight: _duration == d
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      if (_duration == GoalDuration.date && _date != null)
        Text(
          'Fecha: ${_date!.day}/${_date!.month}/${_date!.year}',
          style: _t(10, color: _EditorState._muted),
        ),
      const SizedBox(height: 7),
      Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: const Color(0xFFEEE9FF),
          borderRadius: BorderRadius.circular(17),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.info_outline,
              size: 20,
              color: _EditorState._purple,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Los objetivos continuos no necesitan una fecha final.',
                style: _t(10),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 17),
      _label('Pasos para lograrlo'),
      Text(
        'Convierte tu objetivo en acciones pequeñas',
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
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 7,
        children: [
          _label('Apoyo emocional'),
          Text('· Opcional', style: _t(9, color: _EditorState._muted)),
        ],
      ),
      Text(
        'Elige una intención o un mensaje que te acompañe.',
        style: _t(9, color: _EditorState._muted),
      ),
      const SizedBox(height: 7),
      _field(
        _message,
        'Avanzar con calma, no con perfección',
        key: const ValueKey('goal_message_field'),
      ),
      const SizedBox(height: 18),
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
          _busy ? 'Guardando...' : 'Guardar actividad',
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
  }) => Material(
    color: color,
    borderRadius: BorderRadius.circular(15),
    child: InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const Icon(Icons.check, size: 12),
              const SizedBox(width: 4),
            ],
            Text(
              text,
              style: _t(
                11,
                weight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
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
              hintText: 'Escribe una tarea pequeña',
            ),
          ),
        ),
        IconButton(
          key: ValueKey('goal_step_remove_${step.id}'),
          tooltip: 'Eliminar paso',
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
