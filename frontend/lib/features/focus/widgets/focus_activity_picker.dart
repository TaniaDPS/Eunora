import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_loading_indicator.dart';
import '../../../shared/widgets/eunora_selection_page.dart';
import '../../home/domain/home_dashboard.dart';
import '../domain/focus_overview.dart';
import 'focus_activity_tile.dart';

/// Opens immediately; fetching and retrying stay inside the same page.
/// Closing without confirmation never changes the caller's selection.
Future<({FocusOverview overview, AgendaActivity activity})?>
showFocusActivityPicker({
  required BuildContext context,
  required Future<FocusOverview> Function() load,
  required String? selectedId,
}) =>
    showEunoraSelectionPage<
      ({FocusOverview overview, AgendaActivity activity})
    >(
      context: context,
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
        if (!overview.selectableActivities.any((a) => a.id == _selectedId)) {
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

  Widget _choice(AgendaActivity item, List<AgendaActivity> all) =>
      FocusActivityTile(
        key: ValueKey('focus_picker_${item.id}'),
        activity: item,
        activities: all,
        selected: _selectedId == item.id,
        onTap: () => setState(() => _selectedId = item.id),
      );

  Widget _section({
    required String title,
    required bool expanded,
    required VoidCallback toggle,
    required List<AgendaActivity> items,
    required List<AgendaActivity> all,
    required Color color,
    required Color background,
    required String empty,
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
    final selectable =
        _overview?.selectableActivities ?? const <AgendaActivity>[];
    final goals = selectable.where(_isGoalItem).toList()..sort(_byTitle);
    final activities = selectable.where((a) => !_isGoalItem(a)).toList()
      ..sort((a, b) {
        if (a.hasFixedTime != b.hasFixedTime) return a.hasFixedTime ? -1 : 1;
        if (a.hasFixedTime) {
          final time = a.startsAt.compareTo(b.startsAt);
          if (time != 0) return time;
        }
        return _byTitle(a, b);
      });
    final selected = selectable.where((a) => a.id == _selectedId).firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Cerrar',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back, color: EunoraTokens.ink),
              ),
              Expanded(
                child: Text(
                  'Elegir objetivo o actividad',
                  style: EunoraTypography.pageTitleStyle,
                ),
              ),
            ],
          ),
          Text(
            'Selecciona una opción y confirma tu elección.',
            style: EunoraTypography.secondaryStyle,
          ),
          const SizedBox(height: 10),
          Expanded(
            child: ListView(
              key: const ValueKey('focus_picker_list'),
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
                    empty: 'No tienes objetivos disponibles.',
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
    );
  }
}
