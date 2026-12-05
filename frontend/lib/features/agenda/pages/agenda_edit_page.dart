import 'package:flutter/material.dart';

import '../../../shared/widgets/eunora_goal_picker.dart';
import '../../../shared/widgets/eunora_compact_selector.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../goals/domain/goals_data.dart';
import '../domain/agenda_item.dart';
import '../widgets/agenda_shared_widgets.dart';
import '../../../core/theme/eunora_typography.dart';

part '../widgets/agenda_edit_page_widgets.dart';

/// Pantalla de edición independiente de 05.3 (crear actividad).
/// Retorna un AgendaItem actualizado, 'delete' o null si se cancela.
class EunoraAgendaEditPage extends StatefulWidget {
  const EunoraAgendaEditPage({
    super.key,
    required this.initial,
    this.goalsRepository,
  });

  final AgendaItem initial;
  final GoalsRepository? goalsRepository;

  @override
  State<EunoraAgendaEditPage> createState() => _EunoraAgendaEditPageState();
}

class _EunoraAgendaEditPageState extends State<EunoraAgendaEditPage> {
  late final TextEditingController _title;
  late AgendaActivityKind _kind;
  late TimeOfDay? _time;
  String? _goalId;
  List<EunoraGoal> _goals = const [];

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.initial.title);
    _kind = widget.initial.kind;
    _time = widget.initial.time;
    _goalId = widget.initial.goalId;
    widget.goalsRepository?.addListener(_loadGoals);
    _loadGoals();
  }

  @override
  void dispose() {
    widget.goalsRepository?.removeListener(_loadGoals);
    _title.dispose();
    super.dispose();
  }

  Future<void> _loadGoals() async {
    final repo = widget.goalsRepository;
    if (repo == null) return;
    try {
      final goals = await repo.loadGoals();
      if (!mounted) return;
      setState(() => _goals = goals);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudieron cargar los objetivos.')),
        );
      }
    }
  }

  Future<void> _selectGoal() async {
    await _loadGoals();
    if (!mounted) return;
    final result = await showEunoraGoalPicker(
      context: context,
      goals: _goals,
      selectedId: _goalId,
      noneValue: '__none__',
      keyPrefix: 'agenda_edit_goal',
    );
    if (!mounted || result == null) return;
    setState(() => _goalId = result == '__none__' ? null : result);
  }

  Future<void> _changeTime() async {
    final next = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 9, minute: 0),
      helpText: 'Cambiar horario',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
    );
    if (next != null && mounted) setState(() => _time = next);
  }

  Future<void> _editTitle() async {
    final edited = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        String newTitle = _title.text;

        return AlertDialog(
          title: const Text('Nombre de la actividad'),
          content: TextFormField(
            initialValue: _title.text,
            autofocus: true,
            maxLength: 100,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Actividad',
              hintText: 'Escribe el nombre de la actividad',
            ),
            onChanged: (value) {
              newTitle = value;
            },
            onFieldSubmitted: (value) {
              Navigator.of(dialogContext).pop(value.trim());
            },
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(newTitle.trim());
              },
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    );

    if (!mounted || edited == null || edited.trim().isEmpty) {
      return;
    }

    setState(() {
      _title.text = edited.trim();
    });
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    Navigator.pop(
      context,
      AgendaItem(
        id: widget.initial.id,
        title: title,
        subtitle: widget.initial.subtitle,
        kind: _kind,
        time: _time,
        completed: widget.initial.completed,
        durationMinutes: widget.initial.durationMinutes,
        goalId: _goalId,
        scheduledDate: widget.initial.scheduledDate,
      ),
    );
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar actividad'),
        content: Text(
          '¿Quieres eliminar "${widget.initial.title}" de tu agenda?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Eliminar',
              style: TextStyle(color: EunoraTokens.coral600),
            ),
          ),
        ],
      ),
    );
    if (yes == true && mounted) Navigator.pop(context, 'delete');
  }

  Future<void> _chooseKind() async {
    final category = await showEunoraCategoryPicker(
      context: context,
      selected: GoalCategory.values.byName(_kind.name),
      title: 'Elige una categoría',
      description: '¿Qué tipo de actividad es?',
      keyPrefix: 'agenda_edit_kind',
    );
    if (!mounted || category == null) return;
    _selectKind(AgendaActivityKind.values.byName(category.name));
  }

  void _selectKind(AgendaActivityKind kind) => setState(() => _kind = kind);

  @override
  Widget build(BuildContext context) => _buildEditPage(context);
}
