import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/theme/eunora_tokens.dart';

import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../home/domain/home_repository.dart';
import 'analytics_goal_editor_page.dart';
import '../domain/goals_data.dart';
import '../../messages_interventions/domain/messages_interventions.dart';

/// Figma 03.8: objetivos visibles y editables, con la misma fuente de estado
/// que Enfoque (tareas de demo-proyecto) y la agenda de Inicio.
class EunoraAnalyticsGoalsPage extends StatefulWidget {
  const EunoraAnalyticsGoalsPage({
    super.key,
    required this.repository,
    required this.onTabSelected,
    this.homeRepository,
    this.messagesRepository,
    this.initialGoalId,
  });
  final GoalsRepository repository;
  final HomeRepository? homeRepository;
  final MessagesInterventionsRepository? messagesRepository;
  final String? initialGoalId;
  final ValueChanged<int> onTabSelected;
  @override
  State<EunoraAnalyticsGoalsPage> createState() => _GoalsState();
}

class _GoalsState extends State<EunoraAnalyticsGoalsPage> {
  static const _ink = Color(0xFF26385A);
  static const _muted = Color(0xFF667980);
  List<EunoraGoal> _goals = const [];
  int? _habits;
  bool _loading = true;
  bool _error = false;
  bool _openedInitial = false;
  int _loadRequest = 0;
  final Set<String> _updatingGoals = {};

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(covariant EunoraAnalyticsGoalsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.removeListener(_load);
      widget.repository.addListener(_load);
      _load();
    }
  }

  @override
  void dispose() {
    widget.repository.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_loadRequest;
    try {
      final goals = await widget.repository.loadGoals();
      final home = await widget.homeRepository?.loadToday();
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _goals = goals;
        _habits = home?.metrics.completedHabits;
        _loading = false;
        _error = false;
      });
      final initial = widget.initialGoalId;
      if (!_openedInitial &&
          initial != null &&
          goals.any((g) => g.id == initial)) {
        _openedInitial = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _edit(goals.firstWhere((g) => g.id == initial));
        });
      }
    } catch (_) {
      if (mounted && request == _loadRequest) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  Future<void> _edit([EunoraGoal? goal]) async {
    if (goal != null && _updatingGoals.contains(goal.id)) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EunoraGoalEditorPage(
          repository: widget.repository,
          messagesRepository: widget.messagesRepository,
          goal: goal,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _toggleGoalCompleted(EunoraGoal goal) async {
    if (_updatingGoals.contains(goal.id)) return;
    setState(() => _updatingGoals.add(goal.id));
    try {
      await widget.repository.setGoalCompleted(goal.id, !goal.isCompleted);
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo actualizar el objetivo.')),
        );
      }
    } finally {
      if (mounted) setState(() => _updatingGoals.remove(goal.id));
    }
  }

  Future<void> _archiveGoal(EunoraGoal goal) async {
    if (_updatingGoals.contains(goal.id)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: EunoraTokens.coral50,
        title: const Text('¿Archivar objetivo?'),
        content: Text(
          '«${goal.title}» y sus tareas dejarán de aparecer en los listados. Ya no podrás volver a acceder a este objetivo. Los hábitos y mensajes relacionados se conservarán sin el vínculo con este objetivo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: EunoraTokens.coral600,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Archivar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _updatingGoals.add(goal.id));
    try {
      await widget.repository.deleteGoal(goal.id);
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo archivar el objetivo.')),
        );
      }
    } finally {
      if (mounted) setState(() => _updatingGoals.remove(goal.id));
    }
  }

  TextStyle _t(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = _ink,
  }) {
    final fontSize = switch (size) {
      >= 20 => size,
      >= 16 => 20.0,
      >= 14 => 16.0,
      >= 11 => 14.0,
      >= 10 => 13.0,
      _ => 12.0,
    };

    return EunoraTypography.bodyStyle.copyWith(
      fontSize: fontSize,
      color: color,
      fontWeight: weight,
      height: 1.3,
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

          // Degradado compartido.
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
                  child: Column(
                    children: [
                      _header(),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('goals_scroll'),
                          physics: const ClampingScrollPhysics(),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  6,
                                  18,
                                  22,
                                ),
                                child: _body(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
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

  Widget _header() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 28,
              height: 36,
              child: InkWell(
                key: const ValueKey('goals_back'),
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
                    'Mis objetivos',
                    key: const ValueKey('goals_title'),
                    style: _t(16, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Avanza paso a paso, sin exigirte de más.',
                    style: _t(11, color: _muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _body() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(50),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error) {
      return TextButton(
        onPressed: _load,
        child: const Text('No pudimos cargar tus objetivos. Reintentar'),
      );
    }
    final advanced = _goals
        .where((g) => g.isCompleted || g.completedSteps > 0)
        .length;
    final completedTasks = _goals.fold<int>(0, (n, g) => n + g.completedSteps);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('goals_summary'),
          constraints: const BoxConstraints(minHeight: 102),
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFAF1),
            image: const DecorationImage(
              image: AssetImage('assets/images/banners/goal_banner.png'),
              fit: BoxFit.cover,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEBC879)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Tu avance en los objetivos',
                      style: _t(
                        14,
                        weight: FontWeight.w600,
                        color: Colors.black,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _goals.isEmpty
                          ? 'Aún no tienes objetivos creados'
                          : 'Avanzaste en $advanced de tus ${_goals.length} objetivos',
                      style: _t(
                        12,
                        weight: FontWeight.w500,
                        color: const Color(0xFF7E581F),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$completedTasks tareas completadas'
                      '${_habits == null ? '' : ' · $_habits hábitos hoy'}',
                      style: _t(10, color: _muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Material(
          color: const Color(0xFFEEE9FF),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: const ValueKey('goals_create'),
            onTap: () => _edit(),
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 44,
              child: Center(
                child: Text(
                  '+  Crear objetivo',
                  style: _t(
                    14,
                    weight: FontWeight.w600,
                    color: const Color(0xFF7165BE),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                'Mis objetivos',
                style: _t(16, weight: FontWeight.w600),
              ),
            ),
            Text('${_goals.length} objetivos', style: _t(11, color: _muted)),
          ],
        ),
        const SizedBox(height: 12),
        if (_goals.isEmpty)
          Container(
            key: const ValueKey('goals_empty'),
            padding: const EdgeInsets.all(23),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFD7E4E0)),
            ),
            child: Text(
              'Crea tu primer objetivo y divídelo en pasos pequeños.',
              textAlign: TextAlign.center,
              style: _t(12, color: _muted),
            ),
          )
        else
          for (final goal in _goals) ...[
            _goalCard(goal),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _goalCard(EunoraGoal goal) {
    final (tone, soft, border, categoryLabel, symbol) = switch (goal.category) {
      GoalCategory.wellbeing => (
        const Color(0xFF7165BE),
        const Color(0xFFEEE9FF),
        const Color(0xFFDED6FF),
        'Bienestar',
        Icons.spa_outlined,
      ),
      GoalCategory.study => (
        const Color(0xFF456EAB),
        const Color(0xFFE7F0FC),
        const Color(0xFFCFE1FA),
        'Estudio',
        Icons.assignment_turned_in_outlined,
      ),
      GoalCategory.personal => (
        const Color(0xFFB6538F),
        const Color(0xFFFCEAF5),
        const Color(0xFFF8D5EA),
        'Personal',
        Icons.menu_book_outlined,
      ),
      GoalCategory.work => (
        const Color(0xFF176B66),
        const Color(0xFFDDF4EC),
        const Color(0xFF9ADAC8),
        'Trabajo',
        Icons.work_outline,
      ),
      GoalCategory.other => (
        const Color(0xFF667980),
        const Color(0xFFF1F4F6),
        const Color(0xFFD7E4E0),
        'Otro',
        Icons.flag_outlined,
      ),
    };

    final String? categoryIconAsset = switch (goal.category) {
      GoalCategory.personal => 'assets/icons/features/book.png',
      GoalCategory.study => 'assets/icons/features/task.png',
      GoalCategory.wellbeing => 'assets/icons/decorative/leaves.png',
      GoalCategory.work => null,
      GoalCategory.other => null,
    };

    final durationLabel = switch (goal.duration) {
      GoalDuration.thisWeek => 'Esta semana',
      GoalDuration.thisMonth => 'Este mes',
      GoalDuration.date =>
        goal.deadline == null
            ? 'Con fecha'
            : '${goal.deadline!.day}/${goal.deadline!.month}/${goal.deadline!.year}',
      GoalDuration.noDate => 'Sin fecha',
      GoalDuration.continuous => 'Continuo',
    };
    final summary = goal.isCompleted
        ? 'Objetivo completado · ${goal.totalSteps} ${goal.totalSteps == 1 ? 'tarea' : 'tareas'}'
        : goal.isContinuous
        ? '${goal.completedSteps} acciones realizadas'
        : '${goal.completedSteps} de ${goal.totalSteps} tareas';
    final updating = _updatingGoals.contains(goal.id);

    return Container(
      key: ValueKey('goals_card_${goal.id}'),
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: border),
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
                alignment: Alignment.center,
                decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
                child: categoryIconAsset != null
                    ? Image.asset(
                        categoryIconAsset,
                        width: 22,
                        height: 22,
                        fit: BoxFit.contain,
                        color: tone,
                        colorBlendMode: BlendMode.srcIn,
                        errorBuilder: (_, _, _) =>
                            Icon(symbol, size: 22, color: tone),
                      )
                    : Icon(symbol, size: 22, color: tone),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      goal.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _t(13, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 5,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: soft,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(categoryLabel, style: _t(9, color: tone)),
                        ),
                        Icon(
                          goal.isContinuous
                              ? Icons.all_inclusive
                              : Icons.calendar_today_outlined,
                          size: 13,
                          color: _muted,
                        ),
                        Text(durationLabel, style: _t(9, color: _muted)),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(summary, style: _t(10, color: _muted)),
                  ],
                ),
              ),
            ],
          ),
          if (!goal.isContinuous && goal.totalSteps > 0) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                key: ValueKey('goals_bar_${goal.id}'),
                value: goal.completion,
                minHeight: 8,
                backgroundColor: soft,
                valueColor: AlwaysStoppedAnimation<Color>(tone),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Divider(height: 1, color: border),
          Row(
            children: [
              Switch(
                key: ValueKey('goals_complete_${goal.id}'),
                value: goal.isCompleted,
                activeTrackColor: tone.withValues(alpha: 0.45),
                activeThumbColor: tone,
                onChanged: updating ? null : (_) => _toggleGoalCompleted(goal),
              ),
              Expanded(
                child: Text(
                  goal.isCompleted ? 'Completado' : 'Pendiente',
                  style: _t(
                    12,
                    weight: FontWeight.w500,
                    color: goal.isCompleted ? tone : _muted,
                  ),
                ),
              ),
              IconButton(
                key: ValueKey('goal_edit_${goal.id}'),
                tooltip: 'Editar objetivo',
                onPressed: updating ? null : () => _edit(goal),
                icon: const Icon(
                  Icons.edit_outlined,
                  size: 22,
                  color: EunoraTokens.ink,
                ),
              ),
              IconButton(
                key: ValueKey('goal_archive_${goal.id}'),
                tooltip: 'Archivar objetivo',
                onPressed: updating ? null : () => _archiveGoal(goal),
                icon: Image.asset(
                  'assets/icons/actions/trash.png',
                  width: 22,
                  height: 22,
                  color: updating ? _muted : EunoraTokens.coral600,
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
