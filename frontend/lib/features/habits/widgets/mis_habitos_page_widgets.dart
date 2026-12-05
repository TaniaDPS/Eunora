part of '../pages/mis_habitos_page.dart';

extension _MisHabitosPageWidgets on _EunoraMisHabitosPageState {
  Widget _header() => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 88),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: const ValueKey('habits_back'),
            onTap: widget.onBack ?? () => Navigator.of(context).maybePop(),
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              width: 28,
              height: 28,
              child: Center(
                child: Image.asset(
                  'assets/icons/actions/back.png',
                  width: 24,
                  height: 24,
                  fit: BoxFit.contain,
                  color: const Color(0xFF19796F),
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
            ),
          ),
          const SizedBox(width: 17),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mis hábitos',
                  style: _text(
                    16,
                    FontWeight.w600,
                    color: const Color(0xFF102A31),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Pequeñas acciones que te ayudan a avanzar.',
                  style: _text(
                    12,
                    FontWeight.w400,
                    color: _EunoraMisHabitosPageState._muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _weeklyCard() {
    final planned = [..._todayHabits, ..._flexibleHabits];
    final total = planned.length;
    final done = planned
        .where((habit) => habit.isCompletedOn(_todayFor(habit)))
        .length;
    final fraction = total == 0 ? 0.0 : done / total;
    return Container(
      constraints: const BoxConstraints(minHeight: 121),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFDDF8EF),
        image: const DecorationImage(
          image: AssetImage('assets/images/banners/habits_progress_banner.png'),
          fit: BoxFit.cover,
        ),
        border: Border.all(color: const Color(0xFF9ADAC8)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 80,
            height: 80,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: fraction,
                    strokeWidth: 9,
                    backgroundColor: const Color(0xFFEAFBF5),
                    color: const Color(0xFF3B9B8F),
                    strokeCap: StrokeCap.round,
                  ),
                ),
                Text(
                  '${(fraction * 100).round()}%',
                  style: _text(
                    21,
                    FontWeight.w600,
                    color: _EunoraMisHabitosPageState._teal,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$done de $total',
                  style: _text(
                    24,
                    FontWeight.w600,
                    color: _EunoraMisHabitosPageState._teal,
                  ),
                ),
                Text(
                  total == 0
                      ? 'sin hábitos\nprogramados hoy'
                      : 'hábitos\ncompletados hoy',
                  style: _text(
                    16,
                    FontWeight.w400,
                    color: _EunoraMisHabitosPageState._muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(
    String title, {
    String? action,
    VoidCallback? onAction,
  }) => Row(
    children: [
      Expanded(child: Text(title, style: _text(18, FontWeight.w600))),
      if (action != null)
        TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF5CC2AA),
            padding: EdgeInsets.zero,
            minimumSize: const Size(48, 30),
          ),
          child: Text(
            action,
            style: _text(12, FontWeight.w600, color: const Color(0xFF5CC2AA)),
          ),
        ),
    ],
  );

  Widget _habitCard(Habit habit) {
    final completed = habit.isCompletedOn(_todayFor(habit));
    final tone = _tone(habit.category);
    final progress = habit.completedInWeek(_todayFor(habit));
    final schedule = switch (habit.frequency) {
      HabitFrequency.daily =>
        habit.scheduledTime == null
            ? 'Diario'
            : '${habit.scheduledTime} · Diario',
      HabitFrequency.specificDays =>
        '${_daysLabel(habit.scheduledDays)}'
            '${habit.scheduledTime == null ? '' : ' · ${habit.scheduledTime}'}',
      HabitFrequency.timesPerWeek =>
        '${habit.targetPerWeek} veces por semana'
            '${habit.scheduledTime == null ? ' · Sin horario' : ' · ${habit.scheduledTime}'}',
    };
    final updating = _updating.contains(habit.id);
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _EunoraMisHabitosPageState._border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tone.withValues(alpha: .14),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Image.asset(
                    _habitIconAsset(habit),
                    width: 22,
                    height: 22,
                    fit: BoxFit.contain,
                    color: tone,
                    colorBlendMode: BlendMode.srcIn,
                    errorBuilder: (_, _, _) =>
                        Icon(_iconFor(habit.category), color: tone, size: 22),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      habit.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(11, FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      schedule,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(
                        9,
                        FontWeight.w400,
                        color: _EunoraMisHabitosPageState._muted,
                      ),
                    ),
                    const SizedBox(height: 5),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (
                            var i = 0;
                            i < habit.targetPerWeek.clamp(1, 7);
                            i++
                          ) ...[
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i < progress
                                    ? tone
                                    : const Color(0xFFDEE5E9),
                              ),
                            ),
                            if (i < habit.targetPerWeek.clamp(1, 7) - 1)
                              const SizedBox(width: 7),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$progress de ${habit.targetPerWeek} ${habit.frequency == HabitFrequency.daily ? 'días' : 'veces'}',
                      style: _text(
                        8,
                        FontWeight.w400,
                        color: _EunoraMisHabitosPageState._muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Divider(height: 1, color: _EunoraMisHabitosPageState._border),
          Row(
            children: [
              Switch(
                key: ValueKey('habit_toggle_${habit.id}'),
                value: completed,
                activeTrackColor: EunoraTokens.purple300,
                activeThumbColor: EunoraTokens.purple600,
                onChanged: updating ? null : (_) => _toggle(habit),
              ),
              Expanded(
                child: Text(
                  completed ? 'Completado hoy' : 'Pendiente hoy',
                  style: _text(
                    12,
                    FontWeight.w500,
                    color: completed
                        ? EunoraTokens.purple600
                        : _EunoraMisHabitosPageState._muted,
                  ),
                ),
              ),
              _editButton(habit, disabled: updating),
              _archiveButton(habit, disabled: updating),
            ],
          ),
        ],
      ),
    );
  }

  Widget _editButton(
    Habit habit, {
    VoidCallback? beforeAction,
    bool disabled = false,
  }) => IconButton(
    key: ValueKey(
      beforeAction == null
          ? 'habit_edit_${habit.id}'
          : 'habit_all_edit_${habit.id}',
    ),
    tooltip: 'Editar hábito',
    onPressed: disabled || _updating.contains(habit.id)
        ? null
        : () {
            beforeAction?.call();
            _editHabit(habit);
          },
    icon: const Icon(Icons.edit_outlined, size: 22, color: EunoraTokens.ink),
  );

  Widget _archiveButton(Habit habit, {bool disabled = false}) => IconButton(
    key: ValueKey('habit_archive_${habit.id}'),
    tooltip: 'Archivar hábito',
    onPressed: disabled || _updating.contains(habit.id)
        ? null
        : () => _archiveHabit(habit),
    icon: Image.asset(
      'assets/icons/actions/trash.png',
      width: 22,
      height: 22,
      color: disabled
          ? _EunoraMisHabitosPageState._muted
          : EunoraTokens.coral600,
      colorBlendMode: BlendMode.srcIn,
    ),
  );

  Widget _addButton() => SizedBox(
    height: 48,
    child: Material(
      color: const Color(0xFFEDE8FF),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        key: const ValueKey('habit_add'),
        onTap: _openCreateHabit,
        borderRadius: BorderRadius.circular(24),
        child: Center(
          child: Text(
            '＋  Agregar hábito',
            style: _text(
              14,
              FontWeight.w600,
              color: _EunoraMisHabitosPageState._purple,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _encouragement() => Container(
    constraints: const BoxConstraints(minHeight: 91),
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
    decoration: BoxDecoration(
      color: const Color(0xFFE6F4FC),
      image: const DecorationImage(
        image: AssetImage(
          'assets/images/banners/habits_encouragement_banner.png',
        ),
        fit: BoxFit.cover,
      ),
      border: Border.all(color: const Color(0xFFC7E0F2)),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Avanza a tu propio ritmo',
          textAlign: TextAlign.center,
          style: _text(13, FontWeight.w600, color: const Color(0xFF26385A)),
        ),
        const SizedBox(height: 4),
        Text(
          'La constancia también cuenta.',
          textAlign: TextAlign.center,
          style: _text(11, FontWeight.w400, color: const Color(0xFF5F708F)),
        ),
      ],
    ),
  );
  Widget _emptyState() => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.spa_outlined, size: 42, color: Color(0xFF75BDB0)),
          const SizedBox(height: 12),
          Text(
            'Todavía no tienes hábitos',
            style: _text(16, FontWeight.w600),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            'Puedes crear uno pequeño y adaptado a tu rutina.',
            style: _text(
              12,
              FontWeight.w400,
              color: _EunoraMisHabitosPageState._muted,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _openCreateHabit,
            child: const Text('Agregar hábito'),
          ),
        ],
      ),
    ),
  );

  Widget _state(String message, String action, VoidCallback callback) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, style: _text(13, FontWeight.w500)),
        const SizedBox(height: 10),
        TextButton(onPressed: callback, child: Text(action)),
      ],
    ),
  );
  Widget _inlineEmpty(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Text(
      message,
      style: _text(
        12,
        FontWeight.w400,
        color: _EunoraMisHabitosPageState._muted,
      ),
      textAlign: TextAlign.center,
    ),
  );

  // Muestra todos los hábitos, incluidos los inactivos, para que ninguno
  // quede inaccesible después de pausarlo.
  void _showAll() {
    final updating = <String>{};
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) => SafeArea(
          child: FractionallySizedBox(
            heightFactor: .65,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('Todos mis hábitos', style: _text(17, FontWeight.w600)),
                const SizedBox(height: 8),
                Text(
                  'Consulta tus cumplimientos o activa y pausa tus hábitos cuando quieras.',
                  style: _text(
                    11,
                    FontWeight.w400,
                    color: _EunoraMisHabitosPageState._muted,
                  ),
                ),
                const SizedBox(height: 12),
                for (final habit in _habits)
                  ListTile(
                    key: ValueKey('habit_all_${habit.id}'),
                    leading: IconButton(
                      key: ValueKey('habit_history_${habit.id}'),
                      tooltip: 'Ver cumplimientos',
                      icon: const Icon(Icons.history),
                      onPressed: updating.contains(habit.id)
                          ? null
                          : () {
                              Navigator.pop(sheetContext);
                              _history(habit);
                            },
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    title: Text(
                      habit.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${habit.category} · ${habit.active ? 'Activo' : 'Inactivo'}',
                          style: _text(
                            11,
                            FontWeight.w400,
                            color: _EunoraMisHabitosPageState._muted,
                          ),
                        ),
                        TextButton(
                          key: ValueKey('habit_all_archive_${habit.id}'),
                          onPressed:
                              updating.contains(habit.id) ||
                                  _updating.contains(habit.id)
                              ? null
                              : () {
                                  Navigator.pop(sheetContext);
                                  _archiveHabit(habit);
                                },
                          style: TextButton.styleFrom(
                            foregroundColor: EunoraTokens.coral600,
                            padding: EdgeInsets.zero,
                            alignment: Alignment.centerLeft,
                          ),
                          child: const Text('Archivar'),
                        ),
                      ],
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _editButton(
                          habit,
                          beforeAction: () => Navigator.pop(sheetContext),
                          disabled: updating.contains(habit.id),
                        ),
                        Switch.adaptive(
                          key: ValueKey('habit_active_toggle_${habit.id}'),
                          value: habit.active,
                          onChanged: updating.contains(habit.id)
                              ? null
                              : (enabled) async {
                                  refreshSheet(() {
                                    updating.add(habit.id);
                                  });
                                  try {
                                    await widget.repository.setActive(
                                      habitId: habit.id,
                                      active: enabled,
                                    );
                                    await _load();
                                  } catch (_) {
                                    if (sheetContext.mounted) {
                                      ScaffoldMessenger.of(sheetContext)
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'No pudimos actualizar este hábito.',
                                            ),
                                          ),
                                        );
                                    }
                                  } finally {
                                    if (sheetContext.mounted) {
                                      refreshSheet(() {
                                        updating.remove(habit.id);
                                      });
                                    }
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _tone(String category) => switch (category) {
    'Estudio' => _EunoraMisHabitosPageState._blue,
    'Bienestar' => _EunoraMisHabitosPageState._pink,
    'Personal' => _EunoraMisHabitosPageState._purple,
    _ => const Color(0xFF3B9B8F),
  };

  String _habitIconAsset(Habit habit) {
    final title = habit.title.trim().toLowerCase();

    // Actividad de caminar.
    if (habit.id == 'demo-habit-walk' ||
        title == 'caminar y despejarme' ||
        title == 'caminar y despejarse') {
      return 'assets/icons/wellbeing/walk.png';
    }

    // Hábito independiente.
    final goalId = habit.relatedGoalId;

    if (goalId == null || goalId.isEmpty) {
      return 'assets/icons/features/diary.png';
    }

    // Buscar el objetivo real.
    EunoraGoal? relatedGoal;

    for (final goal in _linkedGoals) {
      if (goal.id == goalId) {
        relatedGoal = goal;
        break;
      }
    }

    // Si el objetivo ya no existe o no pudo cargarse.
    if (relatedGoal == null) {
      return 'assets/icons/features/diary.png';
    }

    // Icono según la categoría real del objetivo.
    return switch (relatedGoal.category) {
      GoalCategory.wellbeing => 'assets/icons/decorative/leaves.png',

      GoalCategory.study => 'assets/icons/features/task.png',

      GoalCategory.personal => 'assets/icons/decorative/heart.png',

      GoalCategory.work => 'assets/icons/features/task.png',

      GoalCategory.other => 'assets/icons/features/goal.png',
    };
  }

  IconData _iconFor(String category) => switch (category) {
    'Estudio' => Icons.menu_book_outlined,
    'Bienestar' => Icons.favorite_border,
    'Personal' => Icons.self_improvement_outlined,
    _ => Icons.directions_walk_outlined,
  };
  String _daysLabel(List<int> days) {
    const names = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
    return days.map((d) => names[d - 1]).join(', ');
  }

  TextStyle _text(
    double size,
    FontWeight weight, {
    Color color = _EunoraMisHabitosPageState._ink,
  }) {
    final double fontSize;

    if (size >= 21) {
      fontSize = size;
    } else if (size >= 18) {
      fontSize = 20;
    } else if (size >= 14) {
      fontSize = 16;
    } else if (size >= 11) {
      fontSize = 14;
    } else if (size >= 10) {
      fontSize = 13;
    } else {
      fontSize = 12;
    }

    return EunoraTypography.bodyStyle.copyWith(
      fontSize: fontSize,
      fontWeight: weight,
      color: color,
      height: 1.30,
    );
  }
}

class _NewHabitData {
  const _NewHabitData({
    required this.title,
    required this.category,
    required this.frequency,
    required this.targetPerWeek,
    required this.days,
    required this.agendaLinked,
  });
  final String title, category;
  final HabitFrequency frequency;
  final int targetPerWeek;
  final List<int> days;
  final bool agendaLinked;
}

class _CreateHabitSheet extends StatefulWidget {
  const _CreateHabitSheet();
  @override
  State<_CreateHabitSheet> createState() => _CreateHabitSheetState();
}

class _CreateHabitSheetState extends State<_CreateHabitSheet> {
  final _controller = TextEditingController();
  HabitFrequency _frequency = HabitFrequency.daily;
  String _category = 'Bienestar';
  bool _agenda = false;
  int _target = 3;
  final Set<int> _days = {DateTime.monday, DateTime.wednesday, DateTime.friday};
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      12,
      20,
      20 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Crear hábito', style: _style(18, FontWeight.w600)),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: '¿Qué quieres hacer?',
              hintText: 'Ej. Salir a caminar',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          Text('Categoría', style: _style(13, FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: ['Bienestar', 'Estudio', 'Personal', 'Trabajo']
                .map(
                  (v) => ChoiceChip(
                    label: Text(v),
                    selected: _category == v,
                    onSelected: (_) => setState(() => _category = v),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 14),
          Text('¿Con qué frecuencia?', style: _style(13, FontWeight.w600)),
          const SizedBox(height: 6),
          SegmentedButton<HabitFrequency>(
            segments: const [
              ButtonSegment(value: HabitFrequency.daily, label: Text('Diario')),
              ButtonSegment(
                value: HabitFrequency.specificDays,
                label: Text('Días'),
              ),
              ButtonSegment(
                value: HabitFrequency.timesPerWeek,
                label: Text('Por semana'),
              ),
            ],
            selected: {_frequency},
            onSelectionChanged: (v) => setState(() => _frequency = v.first),
          ),
          if (_frequency == HabitFrequency.specificDays) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 5,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(['L', 'M', 'X', 'J', 'V', 'S', 'D'][d - 1]),
                    selected: _days.contains(d),
                    onSelected: (v) =>
                        setState(() => v ? _days.add(d) : _days.remove(d)),
                  ),
              ],
            ),
          ],
          if (_frequency == HabitFrequency.timesPerWeek) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Text('Veces por semana'),
                Expanded(
                  child: Slider(
                    value: _target.toDouble(),
                    min: 1,
                    max: 7,
                    divisions: 6,
                    label: '$_target',
                    onChanged: (v) => setState(() => _target = v.round()),
                  ),
                ),
                Text('$_target'),
              ],
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Añadir a mi agenda'),
            value: _agenda,
            onChanged: (v) => setState(() => _agenda = v),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed:
                _controller.text.trim().isEmpty ||
                    (_frequency == HabitFrequency.specificDays && _days.isEmpty)
                ? null
                : () => Navigator.of(context).pop(
                    _NewHabitData(
                      title: _controller.text.trim(),
                      category: _category,
                      frequency: _frequency,
                      targetPerWeek: _frequency == HabitFrequency.daily
                          ? 7
                          : _frequency == HabitFrequency.specificDays
                          ? _days.length
                          : _target,
                      days: _frequency == HabitFrequency.specificDays
                          ? (_days.toList()..sort())
                          : const <int>[],
                      agendaLinked: _agenda,
                    ),
                  ),
            child: const Text('Guardar hábito'),
          ),
        ],
      ),
    ),
  );
  static TextStyle _style(double size, FontWeight weight) =>
      EunoraTypography.bodyStyle.copyWith(
        fontSize: size,
        fontWeight: weight,
        color: const Color(0xFF26385A),
      );
}
