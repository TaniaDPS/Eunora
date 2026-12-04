import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../../shared/widgets/organization_concepts_help.dart';
import '../../goals/domain/goals_data.dart';
import '../domain/habit.dart';
import '../domain/habit_repository.dart';

part '../widgets/agregar_habito_page_widgets.dart';

/// Figma 03.11 · Estadísticas · Agregar hábito.
/// Guarda el nuevo hábito en el mismo repositorio que utiliza 03.10 · Mis hábitos.
class EunoraAgregarHabitoPage extends StatefulWidget {
  const EunoraAgregarHabitoPage({
    super.key,
    required this.habitRepository,
    required this.onTabSelected,
    this.goalsRepository,
    this.habit,
  });

  final HabitRepository habitRepository;
  final GoalsRepository? goalsRepository;
  final Habit? habit;
  final ValueChanged<int> onTabSelected;

  @override
  State<EunoraAgregarHabitoPage> createState() =>
      _EunoraAgregarHabitoPageState();
}

class _EunoraAgregarHabitoPageState extends State<EunoraAgregarHabitoPage> {
  static const _background = Color(0xFFFBFCFA);
  static const _ink = Color(0xFF26385A);
  static const _muted = Color(0xFF7C879A);
  static const _teal = Color(0xFF176B66);
  static const _tealSoft = Color(0xFFF0FBF8);
  static const _tealBorder = Color(0xFF9ADAC8);
  static const _purple = Color(0xFF8A78C7);
  static const _purpleSoft = Color(0xFFEEE9FF);
  static const _border = Color(0xFFE4E9F0);
  static const _amber = Color(0xFF7E581F);
  static const _amberSoft = Color(0xFFFFF9F0);

  final _titleController = TextEditingController();
  final _titleFocus = FocusNode();
  final _draftId = 'habit-${DateTime.now().microsecondsSinceEpoch}';

  HabitFrequency _frequency = HabitFrequency.daily;
  final Set<int> _days = {DateTime.monday, DateTime.wednesday, DateTime.friday};
  int _targetPerWeek = 3;

  List<EunoraGoal> _goals = const [];
  String? _relatedGoalId;
  String _category = 'Bienestar';
  bool _loadingGoals = false;
  bool _goalsFailed = false;

  bool _active = true;
  bool _withSchedule = false;
  TimeOfDay? _scheduledTime;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final habit = widget.habit;
    if (habit != null) {
      _titleController.text = habit.title;
      _frequency = habit.frequency;
      _days
        ..clear()
        ..addAll(habit.scheduledDays);
      _targetPerWeek = habit.targetPerWeek.clamp(1, 7);
      _relatedGoalId = habit.relatedGoalId;
      _category = habit.category;
      _active = habit.active;
      final parts = habit.scheduledTime?.split(':');
      if (parts != null && parts.length >= 2) {
        _scheduledTime = TimeOfDay(
          hour: int.parse(parts[0]),
          minute: int.parse(parts[1]),
        );
        _withSchedule = true;
      }
    }
    _loadGoals();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<void> _loadGoals() async {
    final repository = widget.goalsRepository;
    if (repository == null) return;

    setState(() {
      _loadingGoals = true;
      _goalsFailed = false;
    });
    try {
      final goals = await repository.loadGoals();
      if (!mounted) return;
      setState(() {
        _goals = goals;
        _loadingGoals = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingGoals = false;
        _goalsFailed = true;
      });
    }
  }

  String _categoryFor(GoalCategory category) => switch (category) {
    GoalCategory.wellbeing => 'Bienestar',
    GoalCategory.study => 'Estudio',
    GoalCategory.personal => 'Personal',
    GoalCategory.work => 'Trabajo',
    GoalCategory.other => 'Personal',
  };

  String _goalCategory(GoalCategory category) => switch (category) {
    GoalCategory.wellbeing => 'Bienestar',
    GoalCategory.study => 'Estudio',
    GoalCategory.personal => 'Personal',
    GoalCategory.work => 'Trabajo',
    GoalCategory.other => 'Otro',
  };

  int get _target => switch (_frequency) {
    HabitFrequency.daily => 7,
    HabitFrequency.specificDays => _days.length,
    HabitFrequency.timesPerWeek => _targetPerWeek,
  };

  bool get _canSave =>
      _titleController.text.trim().isNotEmpty &&
      (_frequency != HabitFrequency.specificDays || _days.isNotEmpty) &&
      (!_withSchedule || _scheduledTime != null) &&
      !_saving;

  String _timeLabel(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  Future<void> _chooseTime() async {
    final value = await showTimePicker(
      context: context,
      initialTime: _scheduledTime ?? const TimeOfDay(hour: 9, minute: 0),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: _teal,
            onPrimary: Colors.white,
            surface: _background,
            onSurface: _ink,
          ),
        ),
        child: child!,
      ),
    );
    if (value != null && mounted) {
      setState(() => _scheduledTime = value);
    }
  }

  Future<void> _save() async {
    if (!_canSave) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final habit = Habit(
        id: widget.habit?.id ?? _draftId,
        title: _titleController.text.trim(),
        category: _category,
        frequency: _frequency,
        targetPerWeek: _target,
        completedDates: widget.habit?.completedDates ?? const <DateTime>{},
        timeZone: widget.habit?.timeZone,
        scheduledDays: _frequency == HabitFrequency.specificDays
            ? (_days.toList()..sort())
            : const <int>[],
        scheduledTime: _savedTime(),
        relatedGoalId: _relatedGoalId,
        // Ambas opciones de Figma pertenecen a la agenda:
        // "Sin horario" queda como pendiente y "Elegir horario" lleva una hora.
        agendaLinked: widget.habit?.agendaLinked ?? true,
        active: _active,
      );

      await widget.habitRepository.saveHabit(habit);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'No pudimos guardar el hábito. Inténtalo nuevamente.';
      });
    }
  }

  String? _savedTime() {
    if (!_withSchedule || _scheduledTime == null) return null;
    final chosen = _timeLabel(_scheduledTime!);
    final original = widget.habit?.scheduledTime;
    return original == chosen || original?.startsWith('$chosen:') == true
        ? original
        : chosen;
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFFF7FAF9);

    final horizontal = MediaQuery.sizeOf(context).width < 360 ? 14.0 : 18.0;

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Fondo compartido de Analítica.
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.20,
                child: Image.asset(
                  'assets/images/backgrounds/02_botanical_background_analytic.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                ),
              ),
            ),
          ),

          // Degradado compartido de Analítica.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55, 0.85, 1.0],
                    colors: [
                      bg.withValues(alpha: 0.10),
                      bg.withValues(alpha: 0.0),
                      bg.withValues(alpha: 0.85),
                      bg,
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      horizontal,
                      12,
                      horizontal,
                      18 + MediaQuery.viewInsetsOf(context).bottom,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _header(),
                            const SizedBox(height: 12),
                            OrganizationConceptsHelp(
                              isCreating: widget.habit == null,
                            ),
                            const SizedBox(height: 15),

                            _fieldLabel('¿Qué quieres repetir?'),
                            const SizedBox(height: 8),
                            _activityField(),
                            const SizedBox(height: 15),

                            _relatedGoal(),
                            const SizedBox(height: 15),

                            _frequencySection(),
                            const SizedBox(height: 18),

                            _agendaSection(),
                            const SizedBox(height: 15),

                            _information(),
                            const SizedBox(height: 11),

                            _activeSwitch(),

                            if (_error != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                _error!,
                                style: _text(11, color: Colors.red.shade700),
                              ),
                            ],

                            const SizedBox(height: 26),
                            _saveButton(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                SizedBox(
                  height: 56,
                  child: EunoraBottomNav(
                    selectedIndex: 2,
                    onDestinationSelected: widget.onTabSelected,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _selectGoal() async {
    final result = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      backgroundColor: _background,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
          children: [
            Text(
              'Elige un objetivo',
              style: _text(17, weight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Sin objetivo'),
              trailing: _relatedGoalId == null
                  ? const Icon(Icons.check_circle, color: _teal)
                  : null,
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final goal in _goals)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(goal.title),
                subtitle: Text(_goalCategory(goal.category)),
                trailing: goal.id == _relatedGoalId
                    ? const Icon(Icons.check_circle, color: _teal)
                    : null,
                onTap: () => Navigator.pop(context, goal.id),
              ),
          ],
        ),
      ),
    );

    if (!mounted || result == null) return;
    setState(() {
      _relatedGoalId = result.isEmpty ? null : result;
      final selected = _goals.where((goal) => goal.id == _relatedGoalId);
      if (selected.isNotEmpty) {
        _category = _categoryFor(selected.first.category);
      }
    });
  }

  void _refreshForm() => setState(() {});

  void _setTargetPerWeek(double value) =>
      setState(() => _targetPerWeek = value.round());

  void _selectFrequency(HabitFrequency value) =>
      setState(() => _frequency = value);

  void _toggleDay(int day) =>
      setState(() => _days.contains(day) ? _days.remove(day) : _days.add(day));

  void _selectWithoutSchedule() => setState(() {
    _withSchedule = false;
    _scheduledTime = null;
  });

  Future<void> _selectWithSchedule() async {
    await _chooseTime();

    if (!mounted) return;

    if (_scheduledTime != null) {
      setState(() {
        _withSchedule = true;
      });
    }
  }

  void _setActive(bool value) => setState(() => _active = value);
}
