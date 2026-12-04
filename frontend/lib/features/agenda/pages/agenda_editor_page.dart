import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/api/api_client.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../goals/domain/goals_data.dart';
import '../domain/agenda_item.dart';
import '../widgets/agenda_shared_widgets.dart';
import '../../../core/theme/eunora_typography.dart';

part '../widgets/agenda_editor_page_widgets.dart';

/// 05.3 · Crear y editar una actividad.
/// Los objetivos se obtienen del mismo repositorio que utiliza Analítica.
class EunoraAgendaEditorPage extends StatefulWidget {
  const EunoraAgendaEditorPage({
    super.key,
    this.initial,
    this.unexpected = false,
    this.goalsRepository,
    this.selectedDate,
    this.serverPlanning = false,
    this.planning = false,
    this.onSave,
  });

  final AgendaItem? initial;
  final bool unexpected;
  final GoalsRepository? goalsRepository;
  final DateTime? selectedDate;
  final bool serverPlanning;
  final bool planning;
  final Future<void> Function(AgendaItem)? onSave;

  @override
  State<EunoraAgendaEditorPage> createState() => _EunoraAgendaEditorPageState();
}

class _EunoraAgendaEditorPageState extends State<EunoraAgendaEditorPage> {
  late final TextEditingController _title;
  late AgendaActivityKind _kind;
  TimeOfDay? _time;
  late DateTime _date;
  static const _maxDuration = 1439;
  int _duration = 30;
  late final TextEditingController _customDuration;
  bool _custom = false;
  String? _durationError;
  String? _goalId;
  String? _taskId;
  bool _saving = false;
  final _draftId = 'agenda-${DateTime.now().microsecondsSinceEpoch}';
  List<EunoraGoal> _goals = const [];

  bool get _isHabit => widget.initial?.habitId != null;
  bool get _canDelete =>
      widget.initial != null &&
      !_isHabit &&
      (!widget.serverPlanning ||
          widget.initial!.source != AgendaSource.unplannedTask);

  bool get _isGoalTask => widget.initial?.taskId != null;

  String get _deleteLabel =>
      _isGoalTask ? 'Quitar de la agenda' : 'Eliminar actividad';
  bool get _categoryReadOnly =>
      _isHabit || (widget.serverPlanning && _taskId != null);
  bool get _goalReadOnly =>
      _isHabit ||
      (widget.serverPlanning && widget.initial != null && _taskId != null);

  AgendaActivityKind get _selectedKind {
    final goal = _goals.where((goal) => goal.id == _goalId).firstOrNull;
    return !_isHabit && _categoryReadOnly && goal != null
        ? AgendaActivityKind.values.byName(goal.category.name)
        : _kind;
  }

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(
      text:
          widget.initial?.title ??
          (widget.unexpected ? 'Reunión inesperada' : ''),
    );
    _kind = widget.initial?.kind ?? AgendaActivityKind.wellbeing;
    _time = widget.initial?.time;
    _date = DateUtils.dateOnly(
      widget.initial?.scheduledDate ?? widget.selectedDate ?? DateTime.now(),
    );
    _duration = widget.initial?.durationMinutes ?? 30;
    _custom = !const [15, 30, 45].contains(_duration);
    _customDuration = TextEditingController(
      text: (_custom ? _duration : 60).toString(),
    );
    _goalId = widget.initial?.goalId;
    _taskId = widget.initial?.taskId;
    widget.goalsRepository?.addListener(_loadGoals);
    _loadGoals();
  }

  @override
  void didUpdateWidget(covariant EunoraAgendaEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.goalsRepository != widget.goalsRepository) {
      oldWidget.goalsRepository?.removeListener(_loadGoals);
      widget.goalsRepository?.addListener(_loadGoals);
      _loadGoals();
    }
  }

  @override
  void dispose() {
    widget.goalsRepository?.removeListener(_loadGoals);
    _title.dispose();
    _customDuration.dispose();
    super.dispose();
  }

  Future<void> _loadGoals() async {
    final repository = widget.goalsRepository;
    if (repository == null) return;
    try {
      final goals = await repository.loadGoals();
      if (!mounted || widget.goalsRepository != repository) return;
      setState(() {
        _goals = goals;
        // Un objetivo eliminado ya no debe mantenerse vinculado.
        if (!_goalReadOnly &&
            !widget.serverPlanning &&
            _goalId != null &&
            !goals.any((goal) => goal.id == _goalId)) {
          _goalId = null;
        }
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudieron cargar los objetivos.')),
        );
      }
    }
  }

  Future<void> _chooseGoal() async {
    final repository = widget.goalsRepository;
    if (repository == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Los objetivos no están disponibles.')),
      );
      return;
    }
    // Se consulta nuevamente al abrir para incluir objetivos recién creados.
    try {
      final goals = await repository.loadGoals();
      if (!mounted) return;
      setState(() => _goals = goals);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudieron cargar los objetivos.')),
        );
      }
      return;
    }

    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFFFBFCFA),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Objetivo relacionado',
                style: TextStyle(
                  fontSize: 18,
                  color: EunoraTokens.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Elige uno de tus objetivos. Puedes cambiarlo después.',
                style: TextStyle(fontSize: 12, color: EunoraTokens.muted),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * .52,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      key: const ValueKey('agenda_goal_none'),
                      leading: const Icon(Icons.link_off_outlined),
                      title: const Text('Sin objetivo'),
                      trailing: _goalId == null
                          ? const Icon(
                              Icons.check_circle,
                              color: EunoraTokens.purple600,
                            )
                          : null,
                      onTap: () => Navigator.pop(sheetContext, '__none__'),
                    ),
                    for (final goal in _goals)
                      ListTile(
                        key: ValueKey('agenda_goal_${goal.id}'),
                        leading: Image.asset(
                          'assets/icons/features/goal.png',
                          width: 28,
                          height: 28,
                          fit: BoxFit.contain,
                          color: const Color(0xFF9B8548),
                          colorBlendMode: BlendMode.srcIn,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.flag_outlined,
                            color: EunoraTokens.amber600,
                            size: 28,
                          ),
                        ),
                        title: Text(goal.title),
                        trailing: goal.id == _goalId
                            ? const Icon(
                                Icons.check_circle,
                                color: EunoraTokens.purple600,
                              )
                            : const Icon(Icons.chevron_right),
                        onTap: () => Navigator.pop(sheetContext, goal.id),
                      ),
                    if (_goals.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          'Aún no tienes objetivos. Puedes crearlos en Analítica > Progreso > Mis objetivos.',
                          style: TextStyle(
                            color: EunoraTokens.muted,
                            fontSize: 12,
                          ),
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
    if (!mounted || selected == null) return;
    setState(() {
      _goalId = selected == '__none__' ? null : selected;
      _taskId = null;
    });
  }

  Future<void> _chooseDate() async {
    final today = DateTime.now();
    final result = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(today.year - 5),
      lastDate: DateTime(today.year + 5),
      helpText: 'Elegir fecha',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
    );
    if (result != null && mounted) setState(() => _date = result);
  }

  void _updateCustomDurationError() {
    setState(() {
      _durationError = _validateCustomDuration();
    });
  }

  String? _validateCustomDuration() {
    final text = _customDuration.text.trim();
    final minutes = int.tryParse(text);
    if (text.isEmpty || (minutes != null && minutes < 1)) {
      return 'Ingresa una duración mayor a 0 minutos.';
    }
    if (minutes == null || minutes > _maxDuration) {
      return 'El límite de minutos es de $_maxDuration.';
    }
    return null;
  }

  Future<void> _chooseTime() async {
    final result = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 9, minute: 0),
      helpText: 'Elegir horario',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
    );
    if (result != null && mounted) setState(() => _time = result);
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escribe el nombre de la actividad.')),
      );
      return;
    }
    if (widget.serverPlanning &&
        widget.initial == null &&
        _goalId != null &&
        _taskId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selecciona una tarea del objetivo para planificarla.'),
        ),
      );
      return;
    }
    final time = _time;
    if (widget.planning && time == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Elige un horario.')));
      return;
    }
    if (!_isHabit && _custom) {
      final error = _validateCustomDuration();
      if (error != null) {
        setState(() => _durationError = error);
        return;
      }
    }
    final duration = _isHabit
        ? widget.initial?.durationMinutes
        : _custom
        ? int.parse(_customDuration.text.trim())
        : _duration;
    if (!_isHabit &&
        time != null &&
        duration != null &&
        time.hour * 60 + time.minute + duration >= 1440) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('La actividad debe terminar antes de medianoche.'),
        ),
      );
      return;
    }
    final item = AgendaItem(
      id: widget.initial?.id ?? _draftId,
      title: title,
      subtitle: _isHabit
          ? widget.initial!.subtitle
          : widget.unexpected
          ? 'Personal'
          : '$duration min',
      kind: _selectedKind,
      time: time,
      completed: widget.initial?.completed ?? false,
      durationMinutes: duration,
      goalId: _goalId,
      source:
          widget.initial?.source ??
          (_taskId == null ? AgendaSource.activity : AgendaSource.goalTask),
      taskId: _taskId,
      habitId: widget.initial?.habitId,
      timeZone: widget.initial?.timeZone,
      startTimeValue: widget.initial?.startTimeValue,
      endTimeValue: widget.initial?.endTimeValue,
      scheduledDate: _date,
    );
    setState(() => _saving = true);
    try {
      await widget.onSave?.call(item);
      if (mounted) Navigator.pop(context, item);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ApiException && error.status == 422
                  ? 'Revisa el horario: debe terminar el mismo día y evitar horas ambiguas o inexistentes por cambio de hora.'
                  : '$error',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    if (_saving || !_canDelete) return;
    final name = widget.initial!.title;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_deleteLabel),
        content: Text(
          _isGoalTask
              ? '¿Quieres quitar "$name" de tu agenda? La tarea seguirá en su objetivo.'
              : '¿Quieres eliminar "$name" de tu agenda?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: EunoraTokens.coral600),
            child: Text(_isGoalTask ? 'Quitar' : 'Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) Navigator.pop(context, 'delete');
  }

  void _selectKind(AgendaActivityKind kind) => setState(() => _kind = kind);

  void _selectTask(String? id) => setState(() {
    _taskId = id;
    _title.text = _goals
        .where((goal) => goal.id == _goalId)
        .expand((goal) => goal.steps)
        .firstWhere((step) => step.id == id)
        .title;
  });

  void _clearTime() => setState(() => _time = null);

  void _selectDuration(int value) => setState(() {
    _custom = value == 60;
    _durationError = _custom ? _validateCustomDuration() : null;
    if (!_custom) _duration = value;
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AbsorbPointer(absorbing: _saving, child: _buildEditorPage(context)),
  );
}
