import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_loading_indicator.dart';
import '../../home/domain/home_dashboard.dart';
import '../domain/focus_overview.dart';
import 'focus_activity_tile.dart';

/// Opens immediately; fetching and retrying stay inside the same sheet.
/// Closing without confirmation never changes the caller's selection.
Future<({FocusOverview overview, AgendaActivity activity})?>
showFocusActivityPicker({
  required BuildContext context,
  required Future<FocusOverview> Function() load,
  required String? selectedId,
}) => showModalBottomSheet<({FocusOverview overview, AgendaActivity activity})>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: Colors.white,
  builder: (_) => _FocusActivityPicker(load: load, selectedId: selectedId),
);

class _FocusActivityPicker extends StatefulWidget {
  const _FocusActivityPicker({required this.load, required this.selectedId});

  final Future<FocusOverview> Function() load;
  final String? selectedId;

  @override
  State<_FocusActivityPicker> createState() => _FocusActivityPickerState();
}

class _FocusActivityPickerState extends State<_FocusActivityPicker> {
  FocusOverview? _overview;
  String? _selectedId;
  bool _loading = true;
  bool _error = false;
  bool _goalsExpanded = true;
  bool _activitiesExpanded = true;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.selectedId;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final overview = await widget.load();
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _loading = false;
        if (!overview.eligibleActivities.any((a) => a.id == _selectedId)) {
          _selectedId = null;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _overview = null;
        _loading = false;
        _error = true;
      });
    }
  }

  bool _isGoalItem(AgendaActivity activity) =>
      !activity.isAgendaItem && activity.goalId != null;

  int _byTitle(AgendaActivity a, AgendaActivity b) {
    final title = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return title == 0 ? a.id.compareTo(b.id) : title;
  }

  List<List<AgendaActivity>> _goalGroups(List<AgendaActivity> items) {
    final goals = items.where((a) => a.taskId == null).toList()..sort(_byTitle);
    final tasks = items.where((a) => a.taskId != null).toList()..sort(_byTitle);
    final tasksByGoal = <String, List<AgendaActivity>>{};
    for (final task in tasks) {
      tasksByGoal.putIfAbsent(task.goalId!, () => []).add(task);
    }
    return [
      for (final goal in goals) [goal, ...?tasksByGoal.remove(goal.goalId)],
      ...tasksByGoal.values,
    ];
  }

  Widget _choice(AgendaActivity item, List<AgendaActivity> all) =>
      FocusActivityTile(
        key: ValueKey('focus_picker_${item.id}'),
        activity: item,
        activities: all,
        selected: _selectedId == item.id,
        onTap: () => setState(() => _selectedId = item.id),
      );

  Widget _goalGroup(List<AgendaActivity> group, List<AgendaActivity> all) {
    final hasGoal = group.first.taskId == null;
    final tasks = hasGoal ? group.skip(1) : group;
    final hasTasks = tasks.isNotEmpty;
    return Container(
      key: ValueKey('focus_goal_group_${group.first.goalId}'),
      padding: EdgeInsets.all(hasTasks ? 5 : 6),
      decoration: hasTasks
          ? BoxDecoration(
              color: EunoraTokens.amber50,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: EunoraTokens.amber300),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasGoal) _choice(group.first, all),
          if (hasTasks) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 3),
              child: Row(
                children: [
                  Expanded(
                    child: Container(height: 1, color: EunoraTokens.amber300),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 5,
                    child: Text(
                      hasGoal
                          ? 'Tareas de este objetivo'
                          : 'Tareas del objetivo',
                      textAlign: TextAlign.center,
                      style: EunoraTypography.secondaryStyle.copyWith(
                        color: EunoraTokens.amber700,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(height: 1, color: EunoraTokens.amber300),
                  ),
                ],
              ),
            ),
            for (final task in tasks) ...[
              const SizedBox(height: 4),
              _choice(task, all),
            ],
          ],
        ],
      ),
    );
  }

  Widget _section({
    required String title,
    required bool expanded,
    required VoidCallback toggle,
    required List<AgendaActivity> items,
    required List<AgendaActivity> all,
    required Color color,
    required Color background,
    required String empty,
    bool groupGoals = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Material(
        color: background,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            title,
            style: EunoraTypography.sectionTitleStyle.copyWith(color: color),
          ),
          subtitle: Text(
            '${items.length} ${items.length == 1 ? 'opción' : 'opciones'}',
            style: EunoraTypography.secondaryStyle.copyWith(color: color),
          ),
          trailing: Icon(
            expanded ? Icons.expand_less : Icons.expand_more,
            color: color,
          ),
          onTap: toggle,
        ),
      ),
      if (expanded) ...[
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: Text(empty, style: EunoraTypography.secondaryStyle),
          ),
        if (groupGoals)
          for (final group in _goalGroups(items)) ...[
            const SizedBox(height: 6),
            _goalGroup(group, all),
          ]
        else
          for (final item in items) ...[
            const SizedBox(height: 5),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: _choice(item, all),
            ),
          ],
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final all = _overview?.eligibleActivities ?? const <AgendaActivity>[];
    final goals = all.where(_isGoalItem).toList();
    final activities = all.where((a) => !_isGoalItem(a)).toList()
      ..sort((a, b) {
        if (a.hasFixedTime != b.hasFixedTime) return a.hasFixedTime ? -1 : 1;
        if (a.hasFixedTime) {
          final time = a.startsAt.compareTo(b.startsAt);
          if (time != 0) return time;
        }
        return _byTitle(a, b);
      });
    final selected = all.where((a) => a.id == _selectedId).firstOrNull;
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: constraints.maxHeight * .90,
            maxWidth: 440,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Elegir objetivo o actividad',
                        style: EunoraTypography.pageTitleStyle,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: EunoraTokens.ink),
                    ),
                  ],
                ),
                Text(
                  'Selecciona una opción y confirma tu elección.',
                  style: EunoraTypography.secondaryStyle,
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    key: const ValueKey('focus_picker_list'),
                    shrinkWrap: true,
                    primary: false,
                    physics: const ClampingScrollPhysics(),
                    children: [
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: EunoraLoadingIndicator(
                            label: 'Cargando actividades…',
                          ),
                        )
                      else if (_error)
                        Column(
                          children: [
                            const Text(
                              'No pudimos cargar tus actividades.',
                              textAlign: TextAlign.center,
                            ),
                            TextButton(
                              onPressed: _load,
                              child: const Text('Reintentar'),
                            ),
                          ],
                        )
                      else ...[
                        _section(
                          title: 'Objetivos',
                          expanded: _goalsExpanded,
                          toggle: () =>
                              setState(() => _goalsExpanded = !_goalsExpanded),
                          items: goals,
                          all: all,
                          color: EunoraTokens.amber700,
                          background: EunoraTokens.amber100,
                          empty: 'No tienes objetivos o tareas disponibles.',
                          groupGoals: true,
                        ),
                        const SizedBox(height: 12),
                        _section(
                          title: 'Otras actividades',
                          expanded: _activitiesExpanded,
                          toggle: () => setState(
                            () => _activitiesExpanded = !_activitiesExpanded,
                          ),
                          items: activities,
                          all: all,
                          color: EunoraTokens.teal700,
                          background: EunoraTokens.teal100,
                          empty: 'No tienes otras actividades disponibles para hoy.',
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  key: const ValueKey('focus_picker_confirm'),
                  style: FilledButton.styleFrom(
                    backgroundColor: EunoraTokens.teal700,
                    minimumSize: const Size.fromHeight(46),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: _loading || _error || selected == null
                      ? null
                      : () => Navigator.pop(context, (
                          overview: _overview!,
                          activity: selected,
                        )),
                  child: const Text('Usar actividad'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
