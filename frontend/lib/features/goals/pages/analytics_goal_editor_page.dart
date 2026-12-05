import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/theme/eunora_tokens.dart';

import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../../shared/widgets/eunora_goal_picker.dart';
import '../../../shared/widgets/eunora_compact_selector.dart';
import '../../../shared/widgets/organization_concepts_help.dart';
import '../../messages_interventions/domain/messages_interventions.dart';
import '../widgets/goal_support_message_picker.dart';
import '../domain/goals_data.dart';

part '../widgets/analytics_goal_editor_page_widgets.dart';

class EunoraGoalEditorPage extends StatefulWidget {
  const EunoraGoalEditorPage({
    super.key,
    required this.repository,
    required this.onTabSelected,
    this.goal,
    this.messagesRepository,
  });
  final GoalsRepository repository;
  final ValueChanged<int> onTabSelected;
  final EunoraGoal? goal;
  final MessagesInterventionsRepository? messagesRepository;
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
  String? _supportMessage;
  String? _supportMessageId;
  late GoalCategory _category;
  late GoalDuration _duration;
  DateTime? _date;
  final List<_EditableStep> _steps = [];
  int _next = 0;
  bool _busy = false;
  final _draftId = 'goal-${DateTime.now().microsecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    final goal = widget.goal;
    _title = TextEditingController(text: goal?.title ?? '');
    _supportMessage = goal?.supportMessage;
    _supportMessageId = goal?.supportMessageId;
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

  Future<void> _pickCategory() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final category = await showEunoraCategoryPicker(
      context: context,
      selected: _category,
      description: '¿A qué área pertenece tu objetivo?',
      keyPrefix: 'goal_category',
    );
    if (!mounted || category == null || _busy) return;
    setState(() => _category = category);
  }

  Future<void> _pickDuration() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final value = await showEunoraGoalChoices(
      context: context,
      title: 'Elige un plazo',
      description: 'Selecciona cuándo quieres alcanzar tu objetivo.',
      options: [
        for (final duration in GoalDuration.values)
          Builder(
            builder: (sheetContext) => _durationOption(
              duration,
              onTap: () => Navigator.pop(sheetContext, duration.name),
            ),
          ),
      ],
    );
    if (!mounted || value == null || _busy) return;
    final duration = GoalDuration.values.byName(value);
    if (duration == GoalDuration.date) {
      await _pickDate();
    } else {
      setState(() => _duration = duration);
    }
  }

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
          completed: widget.goal?.completed ?? false,
          supportMessage: _supportMessage,
          supportMessageId: _supportMessageId,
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

  Future<void> _pickSupportMessage() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final choice = await showModalBottomSheet<GoalSupportMessageChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => GoalSupportMessagePicker(
        repository: widget.messagesRepository,
        selectedId: _supportMessageId,
        selectedText: _supportMessage,
      ),
    );
    if (!mounted || choice == null) return;
    setState(() {
      _supportMessage = choice.message?.text;
      _supportMessageId = choice.message?.id;
    });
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
                                    2,
                                    horizontalPadding,
                                    6,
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
              _footer(),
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
