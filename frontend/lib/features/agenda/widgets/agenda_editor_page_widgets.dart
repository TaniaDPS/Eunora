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
                              if (!_goalReadOnly && !_canReplaceTask)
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
                          if (widget.serverPlanning && _goalId != null) ...[
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              key: ValueKey('agenda_task_$_goalId'),
                              initialValue: _taskId,
                              isExpanded: true,
                              menuMaxHeight: 280,
                              hint: const Text(
                                'Seleccionar una tarea (opcional)',
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Tarea del objetivo · Opcional',
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: '__no_task__',
                                  child: Text('Sin tarea específica'),
                                ),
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
                              onChanged:
                                  _goalReadOnly ||
                                      (widget.initial != null &&
                                          !_canReplaceTask)
                                  ? null
                                  : (value) => _selectTask(
                                      value == '__no_task__' ? null : value,
                                    ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          ...[
                            _Label(
                              _categoryReadOnly
                                  ? (_isHabit
                                        ? 'Categoría del hábito'
                                        : 'Categoría del objetivo · Solo lectura')
                                  : '¿Qué tipo de actividad es?',
                            ),
                            const SizedBox(height: 10),
                            EunoraCategorySelector(
                              key: const ValueKey('agenda_category_selector'),
                              category: GoalCategory.values.byName(
                                _selectedKind.name,
                              ),
                              onTap: _categoryReadOnly ? null : _chooseKind,
                            ),
                          ],
                          const SizedBox(height: 18),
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
                                child: EunoraScheduleOption(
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
                                child: EunoraScheduleOption(
                                  key: const ValueKey('agenda_no_time'),
                                  label: 'Sin horario',
                                  selected: _time == null,
                                  onTap: _clearTime,
                                ),
                              ),
                            ],
                          ),
                          if (!_isHabit) ...[
                            const SizedBox(height: 18),
                            const _Label('Duración estimada'),
                            const SizedBox(height: 10),
                            EunoraCompactSelector(
                              key: const ValueKey('agenda_duration_selector'),
                              label: _custom
                                  ? 'Otra duración'
                                  : '$_duration min',
                              icon: const Icon(
                                Icons.schedule,
                                color: EunoraTokens.purple600,
                                size: 20,
                              ),
                              background: Colors.white,
                              tone: EunoraTokens.purple600,
                              onTap: _chooseDuration,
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

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: EunoraTypography.cardTitleStyle.copyWith(color: EunoraTokens.ink),
  );
}
