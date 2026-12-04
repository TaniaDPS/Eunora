part of '../pages/agenda_editor_page.dart';

extension _AgendaEditorPageView on _EunoraAgendaEditorPageState {
  Widget _buildEditorPage(BuildContext context) {
    final editing = widget.initial != null;
    final title = widget.unexpected
        ? 'Agregar actividad inesperada'
        : editing
        ? 'Editar actividad'
        : 'Nueva actividad';
    final subtitle = widget.unexpected
        ? 'Añade lo que apareció en tu día'
        : editing
        ? 'Modifica o elimina una actividad'
        : 'Agrega algo que quieras cuidar hoy';
    final selectedGoal = _goals.where((goal) => goal.id == _goalId);
    final goalTitle = selectedGoal.isEmpty
        ? (_goalId == null
              ? 'Sin objetivo relacionado'
              : 'Objetivo no disponible')
        : selectedGoal.first.title;

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF9),
      body: AgendaBackground(
        flipHorizontally: false,
        child: SafeArea(
          child: Column(
            children: [
              AgendaHeader(title: title, subtitle: subtitle),
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('agenda_editor_scroll'),
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _Label('¿Qué quieres hacer?'),
                          const SizedBox(height: 7),
                          TextField(
                            key: const ValueKey('agenda_activity_title'),
                            controller: _title,
                            readOnly: _categoryReadOnly,
                            decoration: InputDecoration(
                              hintText: 'Leer un libro',
                              suffixIcon: Icon(
                                _categoryReadOnly
                                    ? Icons.lock_outline
                                    : Icons.edit_outlined,
                              ),
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 15,
                                horizontal: 14,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                  color: EunoraTokens.border,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                  color: EunoraTokens.purple600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              const Expanded(
                                child: _Label('Objetivo relacionado'),
                              ),
                              if (!_goalReadOnly)
                                const Text(
                                  'Opcional',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: EunoraTokens.muted,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Material(
                            color: EunoraTokens.amber50,
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              key: const ValueKey('agenda_select_goal'),
                              onTap: _goalReadOnly ? null : _chooseGoal,
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 54,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: EunoraTokens.amber300,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  children: [
                                    Image.asset(
                                      'assets/icons/features/goal.png',
                                      width: 29,
                                      height: 29,
                                      fit: BoxFit.contain,
                                      color: const Color(0xFF9B8548),
                                      colorBlendMode: BlendMode.srcIn,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        goalTitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: EunoraTokens.amber700,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      _goalReadOnly
                                          ? Icons.lock_outline
                                          : Icons.chevron_right,
                                      color: EunoraTokens.amber700,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (widget.serverPlanning &&
                              _goalId != null &&
                              (widget.initial == null || _taskId != null)) ...[
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              key: ValueKey('agenda_task_$_goalId'),
                              initialValue: _taskId,
                              isExpanded: true,
                              menuMaxHeight: 280,
                              hint: const Text('Seleccionar una tarea'),
                              decoration: const InputDecoration(
                                labelText: 'Tarea del objetivo',
                              ),
                              items: [
                                if (_taskId != null &&
                                    !selectedGoal
                                        .expand((goal) => goal.steps)
                                        .any((step) => step.id == _taskId))
                                  DropdownMenuItem(
                                    value: _taskId,
                                    child: Text(
                                      widget.initial?.title ??
                                          'Tarea no disponible',
                                    ),
                                  ),
                                for (final step in selectedGoal.expand(
                                  (goal) => goal.steps,
                                ))
                                  if (!step.completed || step.id == _taskId)
                                    DropdownMenuItem(
                                      value: step.id,
                                      child: Text(
                                        step.title,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                              ],
                              onChanged: widget.initial != null
                                  ? null
                                  : _selectTask,
                            ),
                          ],
                          const SizedBox(height: 26),
                          ...[
                            _Label(
                              _categoryReadOnly
                                  ? (_isHabit
                                        ? 'Categoría del hábito'
                                        : 'Categoría del objetivo · Solo lectura')
                                  : '¿Qué tipo de actividad es?',
                            ),
                            const SizedBox(height: 10),
                            LayoutBuilder(
                              builder: (context, constraints) => Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final kind in AgendaActivityKind.values)
                                    SizedBox(
                                      width:
                                          (constraints.maxWidth >= 420
                                                  ? (constraints.maxWidth -
                                                            32) /
                                                        5
                                                  : (constraints.maxWidth -
                                                            16) /
                                                        3)
                                              .floorToDouble(),
                                      child: AgendaChoiceChip(
                                        key: ValueKey(
                                          'agenda_kind_${kind.name}',
                                        ),
                                        label: kind.label,
                                        selected: _selectedKind == kind,
                                        selectedColor: const [
                                          EunoraTokens.purple100,
                                          EunoraTokens.blue100,
                                          EunoraTokens.pink100,
                                          EunoraTokens.amber100,
                                          EunoraTokens.neutral100,
                                        ][kind.index],
                                        alwaysColored: true,
                                        onTap: _categoryReadOnly
                                            ? null
                                            : () => _selectKind(kind),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 25),
                          const _Label('¿Cuándo quieres hacerlo?'),
                          if (widget.planning && !_isHabit) ...[
                            const SizedBox(height: 9),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                key: const ValueKey('agenda_plan_date'),
                                onPressed: _chooseDate,
                                icon: Image.asset(
                                  'assets/icons/navigation/calendar.png',
                                  width: 20,
                                  height: 20,
                                  color: EunoraTokens.teal700,
                                  fit: BoxFit.contain,
                                ),
                                label: Text(
                                  MaterialLocalizations.of(context)
                                      .formatMediumDate(_date),
                                  textAlign: TextAlign.center,
                                ),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: EunoraTokens.teal700,
                                  side: const BorderSide(
                                    color: EunoraTokens.border,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                  minimumSize: const Size(0, 50),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  textStyle: EunoraTypography.secondaryStyle
                                      .copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                          ],
                          if (_isHabit) ...[
                            const SizedBox(height: 9),
                            const Text(
                              'El horario se aplicará a los días de tu hábito, sin cambiar su frecuencia ni sus cumplimientos.',
                            ),
                          ],
                          const SizedBox(height: 9),
                          Row(
                            children: [
                              Expanded(
                                child: _TimeOption(
                                  key: const ValueKey('agenda_choose_time'),
                                  label:
                                      _time?.format(context) ??
                                      'Elegir horario',
                                  iconPath: 'assets/icons/features/clock.png',
                                  selected: _time != null,
                                  onTap: _chooseTime,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _TimeOption(
                                  key: const ValueKey('agenda_no_time'),
                                  label: 'Sin horario',
                                  selected: _time == null,
                                  onTap: _clearTime,
                                ),
                              ),
                            ],
                          ),
                          if (!_isHabit) ...[
                            const SizedBox(height: 24),
                            const _Label('Duración estimada'),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                for (final value in const [15, 30, 45, 60]) ...[
                                  if (value != 15) const SizedBox(width: 10),
                                  Expanded(
                                    child: AgendaChoiceChip(
                                      key: ValueKey('agenda_duration_$value'),
                                      label: value == 60
                                          ? 'Otra'
                                          : '$value min',
                                      selected: value == 60
                                          ? _custom
                                          : !_custom && _duration == value,
                                      selectedColor: EunoraTokens.blue100,
                                      onTap: () => _selectDuration(value),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (_custom) ...[
                              const SizedBox(height: 14),
                              const _Label('Duración personalizada'),
                              const SizedBox(height: 6),
                              TextField(
                                key: const ValueKey('agenda_custom_duration'),
                                controller: _customDuration,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                style: EunoraTypography.cardTitleStyle.copyWith(
                                  color: EunoraTokens.ink,
                                ),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  suffixIconConstraints: const BoxConstraints(
                                    minHeight: 40,
                                  ),
                                  suffixIcon: Container(
                                    alignment: Alignment.center,
                                    width: 54,
                                    height: 34,
                                    margin: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      color: EunoraTokens.purple50,
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                        color: EunoraTokens.purple100,
                                      ),
                                    ),
                                    child: const Text(
                                      'min',
                                      style: TextStyle(
                                        color: EunoraTokens.ink,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(9),
                                    borderSide: const BorderSide(
                                      color: EunoraTokens.border,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(9),
                                    borderSide: const BorderSide(
                                      color: EunoraTokens.purple600,
                                    ),
                                  ),
                                  errorBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(9),
                                    borderSide: const BorderSide(
                                      color: EunoraTokens.coral600,
                                    ),
                                  ),
                                  focusedErrorBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(9),
                                    borderSide: const BorderSide(
                                      color: EunoraTokens.coral600,
                                    ),
                                  ),
                                  helperText: 'Ingresa una duración en minutos',
                                  errorText: _durationError,
                                  errorMaxLines: 2,
                                ),
                                onChanged: (_) => _updateCustomDurationError(),
                              ),
                            ],
                          ],
                          if (widget.unexpected) ...[
                            const SizedBox(height: 22),
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: EunoraTokens.blue50,
                                border: Border.all(color: EunoraTokens.blue300),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: EunoraTokens.blue100,
                                    child: Image.asset(
                                      'assets/icons/actions/reschedule.png',
                                      width: 24,
                                      height: 24,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.event_repeat,
                                        color: EunoraTokens.blue700,
                                      ),
                                    ),
                                  ),

                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'Los imprevistos también son parte del día. Tu plan puede adaptarse sin perder lo importante.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: EunoraTokens.ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 15),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AgendaPrimaryButton(
                          label: _saving
                              ? 'Guardando…'
                              : widget.unexpected
                              ? 'Reorganizar mi día'
                              : editing
                              ? 'Guardar cambios'
                              : 'Guardar actividad',
                          onPressed: _save,
                        ),
                        if (_canDelete) ...[
                          const SizedBox(height: 6),
                          TextButton.icon(
                            key: const ValueKey('agenda_edit_delete'),
                            onPressed: _delete,
                            icon: Image.asset(
                              'assets/icons/actions/trash.png',
                              width: 22,
                              height: 22,
                              color: EunoraTokens.coral600,
                              fit: BoxFit.contain,
                            ),
                            label: Text(_deleteLabel),
                            style: TextButton.styleFrom(
                              foregroundColor: EunoraTokens.coral600,
                            ),
                          ),
                        ] else ...[
                          const SizedBox(height: 6),
                          TextButton(
                            key: const ValueKey('agenda_cancel'),
                            onPressed: () => Navigator.of(context).pop(),
                            style: TextButton.styleFrom(
                              foregroundColor: EunoraTokens.purple600,
                            ),
                            child: const Text('Cancelar'),
                          ),
                        ],
                      ],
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
}

class _TimeOption extends StatelessWidget {
  const _TimeOption({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.iconPath,
  }) : icon = null;

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final String? iconPath;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? EunoraTokens.teal100 : Colors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: selected ? EunoraTokens.teal400 : EunoraTokens.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (iconPath != null || icon != null) ...[
                if (iconPath != null)
                  Image.asset(
                    iconPath!,
                    width: 20,
                    height: 20,
                    fit: BoxFit.contain,
                  )
                else
                  Icon(icon, size: 20, color: EunoraTokens.teal700),
                const SizedBox(width: 6),
              ],

              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: EunoraTypography.secondaryStyle.copyWith(
                      color: selected ? EunoraTokens.teal700 : EunoraTokens.ink,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: EunoraTypography.cardTitleStyle.copyWith(color: EunoraTokens.ink),
  );
}
