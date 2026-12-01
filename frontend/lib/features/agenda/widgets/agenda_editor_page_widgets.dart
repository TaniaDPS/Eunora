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
        ? 'Seleccionar un objetivo'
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
                            readOnly: widget.serverPlanning && _taskId != null,
                            decoration: InputDecoration(
                              hintText: 'Leer un libro',
                              suffixIcon: const Icon(Icons.edit_outlined),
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
                          const SizedBox(height: 26),
                          ...[
                            _Label(
                              _categoryReadOnly
                                  ? 'Categoría del objetivo · Solo lectura'
                                  : '¿Qué tipo de actividad es?',
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final kind in AgendaActivityKind.values)
                                  AgendaChoiceChip(
                                    key: ValueKey('agenda_kind_${kind.name}'),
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
                              ],
                            ),
                          ],
                          const SizedBox(height: 25),
                          const _Label('¿Cuándo quieres hacerlo?'),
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
                                  backgroundColor: Colors.white,
                                  selected: _time != null,
                                  onTap: _chooseTime,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _TimeOption(
                                  key: const ValueKey('agenda_no_time'),
                                  label: 'Sin horario',
                                  backgroundColor: EunoraTokens.teal100,
                                  selected: _time == null,
                                  onTap: _clearTime,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 29),
                          const _Label('Duración estimada'),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              for (final value in const [15, 30, 45, 60]) ...[
                                if (value != 15) const SizedBox(width: 10),
                                Expanded(
                                  child: AgendaChoiceChip(
                                    key: ValueKey('agenda_duration_$value'),
                                    label: value == 60 ? 'Otra' : '$value min',
                                    selected: _duration == value,
                                    selectedColor: EunoraTokens.blue100,
                                    onTap: () => _selectDuration(value),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 28),
                          const _Label('Vincular a un objetivo'),
                          const SizedBox(height: 8),
                          Material(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              key: const ValueKey('agenda_select_goal'),
                              onTap:
                                  widget.serverPlanning &&
                                      widget.initial != null
                                  ? null
                                  : _chooseGoal,
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                height: 54,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: EunoraTokens.border,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  children: [
                                    Image.asset(
                                      'assets/icons/features/goal.png',
                                      width: 32,
                                      height: 32,
                                      fit: BoxFit.contain,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        goalTitle,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: EunoraTokens.ink,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right,
                                      color: EunoraTokens.muted,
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
                        if (!editing) ...[
                          const SizedBox(height: 6),
                          TextButton(
                            key: const ValueKey('agenda_cancel'),
                            onPressed: () => Navigator.of(context).pop(),
                            style: TextButton.styleFrom(
                              foregroundColor: EunoraTokens.purple600,
                            ),
                            child: const Text('Cancelar'),
                          ),
                        ] else if (!widget.serverPlanning ||
                            widget.initial?.source !=
                                AgendaSource.unplannedTask) ...[
                          const SizedBox(height: 6),
                          TextButton.icon(
                            onPressed: () => Navigator.pop(context, 'delete'),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Quitar de la agenda'),
                            style: TextButton.styleFrom(
                              foregroundColor: EunoraTokens.coral600,
                            ),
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
    required this.backgroundColor,
    required this.onTap,
    this.iconPath,
  }) : icon = null;

  final String label;
  final bool selected;
  final Color backgroundColor;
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
            color: backgroundColor,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: selected ? EunoraTokens.ink : EunoraTokens.border,
              width: selected ? 2 : 1,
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
                      color: EunoraTokens.teal700,
                      fontWeight: FontWeight.w500,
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
