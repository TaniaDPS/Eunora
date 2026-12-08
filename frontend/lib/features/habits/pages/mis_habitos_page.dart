import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/calendar_zone.dart';
import '../../../core/api/api_client.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../../core/theme/eunora_tokens.dart';
import '../domain/habit.dart';
import '../domain/habit_repository.dart';
import '../../goals/domain/goals_data.dart';
import 'agregar_habito_page.dart';

part '../widgets/mis_habitos_page_widgets.dart';

/// Figma 03.10 · Estadísticas · Mis hábitos (360 × 800 de referencia).
/// La pantalla recibe los datos mediante HabitRepository; no contiene métricas fijas.
class EunoraMisHabitosPage extends StatefulWidget {
  const EunoraMisHabitosPage({
    super.key,
    required this.repository,
    required this.onTabSelected,
    this.goalsRepository,
    this.onBack,
    this.allHabitsOnly = false,
  });

  final HabitRepository repository;
  final ValueChanged<int> onTabSelected;
  final VoidCallback? onBack;
  final GoalsRepository? goalsRepository;
  final bool allHabitsOnly;

  @override
  State<EunoraMisHabitosPage> createState() => _EunoraMisHabitosPageState();
}

class _EunoraMisHabitosPageState extends State<EunoraMisHabitosPage> {
  static const _ink = Color(0xFF26385A);
  static const _muted = Color(0xFF7C879A);
  static const _teal = Color(0xFF176B66);
  static const _border = Color(0xFFE4E9F0);
  static const _purple = Color(0xFF7C63C2);
  static const _pink = Color(0xFFD66EAB);
  static const _blue = Color(0xFF5F92DA);

  List<Habit> _habits = const [];
  List<EunoraGoal> _linkedGoals = const [];
  bool _loading = true;
  bool _failed = false;
  int _request = 0;
  final Set<String> _updating = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant EunoraMisHabitosPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) _load();
  }

  Future<void> _load() async {
    final request = ++_request;

    setState(() {
      _loading = true;
      _failed = false;
    });

    try {
      final habits = await widget.repository.loadHabits();

      // Los objetivos se consultan desde su repositorio real.
      List<EunoraGoal> goals = [];

      if (widget.goalsRepository != null) {
        try {
          goals = await widget.goalsRepository!.loadGoals();
        } catch (_) {
          // Si fallan los objetivos, los hábitos siguen disponibles.
          goals = [];
        }
      }

      if (!mounted || request != _request) return;

      setState(() {
        _habits = habits;
        _linkedGoals = goals;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;

      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  DateTime _todayFor(Habit habit) {
    final now = DateTime.now();
    final zone = habit.timeZone;
    return zone == null ? habitDay(now) : CalendarZone.dateAt(now, zone);
  }

  List<Habit> get _active => _habits.where((h) => h.active).toList();
  List<Habit> get _todayHabits => _active.where((habit) {
    if (habit.frequency == HabitFrequency.daily) return true;
    if (habit.frequency == HabitFrequency.specificDays) {
      return habit.scheduledDays.contains(_todayFor(habit).weekday);
    }
    return false;
  }).toList();

  List<Habit> get _flexibleHabits => _active
      .where((habit) => habit.frequency == HabitFrequency.timesPerWeek)
      .toList();

  Future<void> _toggle(Habit habit) async {
    if (_updating.contains(habit.id)) return;
    final day = _todayFor(habit);
    setState(() => _updating.add(habit.id));
    try {
      await widget.repository.setCompleted(
        habitId: habit.id,
        date: day,
        completed: !habit.isCompletedOn(day),
      );
      if (mounted) await _load();
    } catch (error) {
      if (mounted) {
        final message =
            error is ApiException &&
                [
                  'habit_future_date',
                  'habit_completion_invalid',
                ].contains(error.code)
            ? error.message
            : 'No pudimos guardar el cumplimiento. Reintenta.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _updating.remove(habit.id));
    }
  }

  Future<void> _toggleActive(Habit habit) async {
    if (_updating.contains(habit.id)) return;
    setState(() => _updating.add(habit.id));
    try {
      await widget.repository.setActive(
        habitId: habit.id,
        active: !habit.active,
      );
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos actualizar el hábito. Reintenta.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _updating.remove(habit.id));
    }
  }

  Future<void> _showHistory(Habit habit) async {
    final dates = habit.completedDates.toList()..sort((a, b) => b.compareTo(a));
    final cutoff = habitDay(DateTime.now()).subtract(const Duration(days: 365));
    final recent = dates.where((date) => !date.isBefore(cutoff)).toList();
    String format(DateTime date) =>
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cumplimientos registrados'),
        content: SizedBox(
          width: double.maxFinite,
          child: recent.isEmpty
              ? const Text('Todavía no hay cumplimientos registrados.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Últimos 366 días. La meta semanal usa la configuración actual.',
                    ),
                    const SizedBox(height: 12),
                    ...recent.map(
                      (date) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(format(date)),
                      ),
                    ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<void> _editHabit(Habit habit) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EunoraAgregarHabitoPage(
          habitRepository: widget.repository,
          goalsRepository: widget.goalsRepository,
          onTabSelected: widget.onTabSelected,
          habit: habit,
        ),
      ),
    );
    if (mounted && result == true) await _load();
  }

  Future<void> _archiveHabit(Habit habit) async {
    if (_updating.contains(habit.id)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: EunoraTokens.coral50,
        title: const Text('¿Archivar hábito?'),
        content: Text(
          '«${habit.title}» dejará de aparecer en tus hábitos y en tu agenda. Ya no podrás volver a acceder a este hábito. Sus registros de cumplimiento se conservarán. El objetivo relacionado, si existe, se conservará sin cambios.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: EunoraTokens.coral600,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Archivar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _updating.contains(habit.id)) return;
    setState(() => _updating.add(habit.id));
    try {
      await widget.repository.archiveHabit(habit.id);
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos archivar el hábito. Reintenta.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _updating.remove(habit.id));
    }
  }

  Future<void> _openCreateHabit() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EunoraAgregarHabitoPage(
          habitRepository: widget.repository,
          goalsRepository: widget.goalsRepository,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );

    if (!mounted || result != true) return;

    await _load();
  }

  void _openAllHabits() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraMisHabitosPage(
          repository: widget.repository,
          goalsRepository: widget.goalsRepository,
          onTabSelected: widget.onTabSelected,
          onBack: () => Navigator.of(context).pop(),
          allHabitsOnly: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFFF7FAF9);

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Mismo fondo de Analítica.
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

          // Mismo degradado de Analítica.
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
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return Column(
                        children: [
                          _header(),

                          Expanded(
                            child: _loading
                                ? const Center(
                                    child: CircularProgressIndicator(
                                      color: _teal,
                                    ),
                                  )
                                : _failed
                                ? _state(
                                    'No pudimos cargar tus hábitos.',
                                    'Reintentar',
                                    _load,
                                  )
                                : _habits.isEmpty
                                ? _emptyState()
                                : widget.allHabitsOnly
                                ? SingleChildScrollView(
                                    key: const ValueKey('all_habits_scroll'),
                                    physics: const ClampingScrollPhysics(),
                                    padding: const EdgeInsets.fromLTRB(
                                      18,
                                      0,
                                      18,
                                      14,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Text(
                                          '${_habits.length} hábitos guardados',
                                          style: _text(13, FontWeight.w500),
                                        ),
                                        const SizedBox(height: 12),
                                        for (final habit in _habits) ...[
                                          _habitCard(habit),
                                          const SizedBox(height: 8),
                                        ],
                                        const SizedBox(height: 8),
                                        _addButton(),
                                      ],
                                    ),
                                  )
                                : SingleChildScrollView(
                                    key: const ValueKey('habits_scroll'),
                                    physics: const ClampingScrollPhysics(),
                                    padding: EdgeInsets.fromLTRB(
                                      18,
                                      0,
                                      18,
                                      constraints.maxHeight < 740 ? 8 : 14,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _weeklyCard(),
                                        const SizedBox(height: 22),

                                        _sectionTitle(
                                          'Hábitos de hoy',
                                          action: 'Ver todos',
                                          onAction: _openAllHabits,
                                        ),
                                        const SizedBox(height: 10),

                                        if (_todayHabits.isEmpty)
                                          _inlineEmpty(
                                            'No tienes hábitos programados para hoy.',
                                          )
                                        else
                                          for (final habit in _todayHabits) ...[
                                            _habitCard(habit),
                                            const SizedBox(height: 8),
                                          ],

                                        if (_flexibleHabits.isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          _sectionTitle('Flexibles'),
                                          const SizedBox(height: 10),
                                          for (final habit
                                              in _flexibleHabits) ...[
                                            _habitCard(habit),
                                            const SizedBox(height: 8),
                                          ],
                                        ],

                                        const SizedBox(height: 8),
                                        _addButton(),
                                        const SizedBox(height: 8),
                                        _encouragement(),
                                      ],
                                    ),
                                  ),
                          ),
                        ],
                      );
                    },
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
}
