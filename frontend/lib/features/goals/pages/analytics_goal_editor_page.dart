import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/theme/eunora_tokens.dart';

import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../../shared/widgets/organization_concepts_help.dart';
import '../domain/goals_data.dart';

part '../widgets/analytics_goal_editor_page_widgets.dart';

class EunoraGoalEditorPage extends StatefulWidget {
  const EunoraGoalEditorPage({
    super.key,
    required this.repository,
    required this.onTabSelected,
    this.goal,
  });
  final GoalsRepository repository;
  final ValueChanged<int> onTabSelected;
  final EunoraGoal? goal;
  @override
  State<EunoraGoalEditorPage> createState() => _EditorState();
}

class _EditableStep {
  _EditableStep(this.id, String title, this.done)
    : text = TextEditingController(text: title);
  final String id;
  final TextEditingController text;
  bool done;
  void dispose() => text.dispose();
}

class _EditorState extends State<EunoraGoalEditorPage> {
  static const _ink = Color(0xFF26385A);
  static const _muted = Color(0xFF667980);
  static const _purple = Color(0xFF8A78C7);
  static const _border = Color(0xFFE4E9F0);
  late final TextEditingController _title;
  late final TextEditingController _message;
  late GoalCategory _category;
  late GoalDuration _duration;
  DateTime? _date;
  final List<_EditableStep> _steps = [];
  int _next = 0;
  bool _busy = false;
  bool _completed = false;
  final _draftId = 'goal-${DateTime.now().microsecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    final goal = widget.goal;
    _completed = goal?.completed ?? false;
    _title = TextEditingController(text: goal?.title ?? '');
    _message = TextEditingController(text: goal?.supportMessage ?? '');
    _category = goal?.category ?? GoalCategory.study;
    _duration = goal?.duration ?? GoalDuration.thisMonth;
    _date = goal?.deadline;
    if (goal != null) {
      _steps.addAll(
        goal.steps.map(
          (step) => _EditableStep(step.id, step.title, step.completed),
        ),
      );
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    for (final step in _steps) {
      step.dispose();
    }
    super.dispose();
  }

  // Usa la escala tipográfica oficial, sin tamaños arbitrarios.
  TextStyle _t(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = _ink,
  }) {
    final TextStyle base;
    if (size <= 12) {
      base = EunoraTypography.captionStyle;
    } else if (size <= 13) {
      base = EunoraTypography.secondaryStyle;
    } else if (size <= 14) {
      base = EunoraTypography.bodyStyle;
    } else if (size <= 16) {
      base = EunoraTypography.sectionTitleStyle;
    } else {
      base = EunoraTypography.pageTitleStyle;
    }
    return base.copyWith(color: color, fontWeight: weight);
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  void _addStep() => setState(() {
    _next++;
    _steps.add(
      _EditableStep(
        '${widget.goal?.id ?? 'nuevo'}-${DateTime.now().microsecondsSinceEpoch}-$_next',
        '',
        false,
      ),
    );
  });

  void _selectCategory(GoalCategory category) =>
      setState(() => _category = category);
  void _setCompleted(bool value) => setState(() => _completed = value);

  void _selectDuration(GoalDuration duration) =>
      setState(() => _duration = duration);

  void _setStepDone(_EditableStep step, bool value) =>
      setState(() => step.done = value);

  void _removeStep(int index) => setState(() {
    final removed = _steps.removeAt(index);
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
  });
  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 10),
    );
    if (date != null && mounted) {
      setState(() {
        _date = date;
        _duration = GoalDuration.date;
      });
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_title.text.trim().isEmpty) {
      _toast('Escribe el nombre del objetivo.');
      return;
    }
    if (_duration == GoalDuration.date && _date == null) {
      _toast('Selecciona una fecha para el objetivo.');
      return;
    }
    final steps = [
      for (final step in _steps)
        if (step.text.text.trim().isNotEmpty)
          GoalStep(
            id: step.id,
            title: step.text.text.trim(),
            completed: step.done,
          ),
    ];
    setState(() => _busy = true);
    try {
      await widget.repository.saveGoal(
        EunoraGoal(
          id: widget.goal?.id ?? _draftId,
          title: _title.text.trim(),
          category: _category,
          duration: _duration,
          deadline: _duration == GoalDuration.date ? _date : null,
          steps: steps,
          completed: _completed,
          supportMessage: _message.text.trim().isEmpty
              ? null
              : _message.text.trim(),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        _toast('No se pudo guardar el objetivo.');
      }
    }
  }

  Future<void> _delete() async {
    final goal = widget.goal;
    if (goal == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Archivar objetivo?'),
        content: Text(
          '«${goal.title}» dejará de aparecer en la lista. Sus tareas y relaciones se conservan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Archivar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.repository.deleteGoal(goal.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        _toast('No se pudo archivar el objetivo.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF7FAF9),
    body: Stack(
      fit: StackFit.expand,
      children: [
        // El fondo se extiende también detrás de la barra de estado.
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
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55, 0.85, 1.0],
                  colors: [
                    const Color(0xFFF7FAF9).withValues(alpha: 0.10),
                    const Color(0xFFF7FAF9).withValues(alpha: 0.0),
                    const Color(0xFFF7FAF9).withValues(alpha: 0.85),
                    const Color(0xFFF7FAF9),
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
                        key: const ValueKey('goal_editor_scroll'),
                        physics: const ClampingScrollPhysics(),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final horizontalPadding =
                                    constraints.maxWidth < 360 ? 10.0 : 18.0;
                                return Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    horizontalPadding,
                                    4,
                                    horizontalPadding,
                                    20,
                                  ),
                                  child: _body(),
                                );
                              },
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
