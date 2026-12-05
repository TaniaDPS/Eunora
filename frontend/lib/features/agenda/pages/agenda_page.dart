import 'package:flutter/material.dart';

import '../../../core/api/api_agenda_store.dart';
import '../../../core/api/api_client.dart';
import '../../habits/pages/agregar_habito_page.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../goals/domain/goals_data.dart';
import '../../messages_interventions/domain/messages_interventions.dart';
import '../../goals/pages/analytics_goal_editor_page.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import 'agenda_editor_page.dart';
import 'agenda_edit_page.dart';
import '../data/agenda_session_store.dart';
import '../domain/agenda_item.dart';
import 'agenda_replan_page.dart';
import 'agenda_server_replan_page.dart';
import '../widgets/agenda_shared_widgets.dart';
import '../../../core/theme/eunora_typography.dart';

part '../widgets/agenda_page_sections.dart';
part '../widgets/agenda_day_widgets.dart';
part '../widgets/agenda_item_widgets.dart';

// Recupera el ancho del viewport cuando los tests proporcionan un
// MediaQuery sin tamaño explícito.
double _agendaScreenWidth(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width > 0) return width;
  final view = View.of(context);
  return view.physicalSize.width / view.devicePixelRatio;
}

/// 05.1 · Agenda · Mi día. Distribución basada en el frame Figma 82:10.
/// Los datos siguen viviendo en AgendaSessionStore: no se inventa persistencia.
class EunoraAgendaPage extends StatefulWidget {
  const EunoraAgendaPage({
    super.key,
    this.onTabSelected,
    this.store,
    this.goalsRepository,
    this.messagesRepository,
  });

  final ValueChanged<int>? onTabSelected;
  final AgendaSessionStore? store;
  final GoalsRepository? goalsRepository;
  final MessagesInterventionsRepository? messagesRepository;

  @override
  State<EunoraAgendaPage> createState() => _EunoraAgendaPageState();
}

class _EunoraAgendaPageState extends State<EunoraAgendaPage> {
  static const _ink = Color(0xFF26385A);
  static const _subtle = Color(0xFF667980);

  bool scheduled = true;
  late final List<AgendaItem> _items;
  late final AgendaSessionStore _store;
  late DateTime _selectedDate;
  bool _loading = false;
  bool _busy = false;
  bool _loadError = false;

  @override
  void initState() {
    super.initState();

    _store = widget.store ?? AgendaSessionStore();
    _items = _store.items;
    _selectedDate = _store.calendarToday;
    _store.addListener(_storeChanged);
    if (_store.usesServerData) _loadDay();
  }

  void _storeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_storeChanged);
    super.dispose();
  }

  Future<void> _loadDay() async {
    final day = _selectedDate;
    setState(() {
      _loading = true;
      _loadError = false;
    });
    try {
      await _store.loadDay(day);
    } catch (_) {
      if (mounted && day == _selectedDate) setState(() => _loadError = true);
    } finally {
      if (mounted && day == _selectedDate) setState(() => _loading = false);
    }
  }

  void _selectDate(DateTime date) {
    if (_busy) return;
    setState(() {
      _selectedDate = DateUtils.dateOnly(date);
    });
    if (_store.usesServerData) _loadDay();
  }

  Future<void> _chooseDate() async {
    if (_busy) return;
    final today = _store.calendarToday;

    final selected = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(today.year - 5),
      lastDate: DateTime(today.year + 5),
      helpText: 'Selecciona un día',
      cancelText: 'Cancelar',
      confirmText: 'Ver día',
    );

    if (selected != null && mounted) {
      _selectDate(selected);
    }
  }

  static const _weekdays = <String>[
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];

  static const _months = <String>[
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];

  String _formatSelectedDate(DateTime date) {
    final weekday = _weekdays[date.weekday - 1];
    final month = _months[date.month - 1];
    final capitalizedWeekday =
        '${weekday[0].toUpperCase()}${weekday.substring(1)}';
    return '$capitalizedWeekday, ${date.day} de $month';
  }

  String get _agendaListTitle =>
      DateUtils.isSameDay(_selectedDate, _store.calendarToday)
      ? 'Agenda de hoy'
      : 'Agenda del día';

  DateTime _dateOf(AgendaItem item) =>
      DateUtils.dateOnly(item.scheduledDate ?? _store.calendarToday);

  List<AgendaItem> get _dayItems => _items
      .where((item) => DateUtils.isSameDay(_dateOf(item), _selectedDate))
      .toList();

  List<AgendaItem> get _visible =>
      _dayItems
          .where((item) => scheduled ? item.time != null : item.time == null)
          .toList()
        ..sort((a, b) {
          final aMinutes = a.time == null
              ? 24 * 60
              : a.time!.hour * 60 + a.time!.minute;
          final bMinutes = b.time == null
              ? 24 * 60
              : b.time!.hour * 60 + b.time!.minute;
          return aMinutes.compareTo(bMinutes);
        });

  int get _planned => _dayItems.where((item) => item.time != null).length;

  int get _done =>
      _dayItems.where((item) => item.time != null && item.completed).length;

  double get _progress => _planned == 0 ? 0 : _done / _planned;

  // El diseño de referencia es de 360 px. A 320 px evitamos que el
  // contenido de las tarjetas se comprima verticalmente: la lista ya es
  // desplazable, por lo que puede crecer sin desbordar los RenderFlex.
  bool get _narrowScreen => _agendaScreenWidth(context) < 340;

  void _selectTab(int index) {
    Navigator.pop(context);
    widget.onTabSelected?.call(index);
  }

  Future<void> _add({bool unexpected = false}) async {
    if (_busy || _loading || _loadError) return;
    if (unexpected && _store is ApiAgendaStore) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              EunoraAgendaServerReplanPage(store: _store, day: _selectedDate),
        ),
      );
      if (mounted) await _loadDay();
      return;
    }
    final item = await Navigator.push<AgendaItem>(
      context,
      MaterialPageRoute(
        builder: (_) => EunoraAgendaEditorPage(
          unexpected: unexpected,
          goalsRepository: widget.goalsRepository,
          selectedDate: _selectedDate,
          serverPlanning: _store.usesServerData,
          onSave: _store.usesServerData ? _store.add : null,
        ),
      ),
    );
    if (!mounted || item == null) return;
    if (_store.usesServerData) return;
    if (unexpected && _store.supportsLocalReplanning) {
      final replanned = await Navigator.push<AgendaItem>(
        context,
        MaterialPageRoute(
          builder: (_) => EunoraAgendaReplanPage(newItem: item, items: _items),
        ),
      );
      if (!mounted || replanned == null) return;
      await _mutate(() => _store.add(replanned));
    } else {
      await _mutate(() => _store.add(item));
    }
  }

  Future<void> _editHabit(AgendaItem item, {bool planning = false}) async {
    final remote = _store;
    final habitId = item.habitId;
    if (remote is! ApiAgendaStore || habitId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El hábito ya no está disponible.')),
      );
      return;
    }
    await _mutate(() async {
      final habit = (await remote.habits.loadHabits())
          .where((h) => h.id == habitId)
          .firstOrNull;
      if (!mounted) return;
      if (habit == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('El hábito ya no está disponible.')),
        );
        return;
      }
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => EunoraAgregarHabitoPage(
            habitRepository: remote.habits,
            goalsRepository: widget.goalsRepository ?? remote.goals,
            habit: habit,
            onTabSelected: (_) {},
          ),
        ),
      );
      if (!mounted || saved != true) return;
      await remote.loadDay(_selectedDate);
      if (!mounted || !planning) return;
      if (remote.items.any((i) => i.habitId == habitId && i.time != null)) {
        setState(() => scheduled = true);
      }
    });
  }

  Future<void> _edit(AgendaItem item) async {
    if (_busy || _loading || _loadError) return;
    if (item.source == AgendaSource.habit || item.habitId != null) {
      await _editHabit(item);
      return;
    }
    final result = await Navigator.push<Object>(
      context,
      MaterialPageRoute(
        builder: (_) => _store.usesServerData
            ? EunoraAgendaEditorPage(
                initial: item,
                goalsRepository:
                    widget.goalsRepository ??
                    (_store is ApiAgendaStore ? _store.goals : null),
                serverPlanning: true,
                onSave: _store.update,
              )
            : EunoraAgendaEditPage(
                initial: item,
                goalsRepository: widget.goalsRepository,
              ),
      ),
    );
    if (!mounted || result == null) return;
    if (result == 'delete') {
      await _mutate(() => _store.remove(item.id));
    } else if (result is AgendaItem) {
      if (_store.usesServerData) return;
      await _mutate(() => _store.update(result));
    }
  }

  // Planificar abre el editor del elemento original, según su tipo.
  Future<void> _plan(AgendaItem item) async {
    if (_busy || _loading || _loadError) return;
    if (item.source == AgendaSource.habit || item.habitId != null) {
      await _editHabit(item, planning: true);
      return;
    }
    final result = await Navigator.push<Object>(
      context,
      MaterialPageRoute(
        builder: (_) => EunoraAgendaEditorPage(
          initial: item,
          goalsRepository:
              widget.goalsRepository ??
              (_store is ApiAgendaStore ? _store.goals : null),
          selectedDate: _selectedDate,
          serverPlanning: _store.usesServerData,
          planning: true,
          onSave: _store.update,
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (result == 'delete') {
      await _mutate(() => _store.remove(item.id));
      return;
    }
    if (result is! AgendaItem) return;
    setState(() {
      scheduled = true;
      _selectedDate = result.scheduledDate ?? _selectedDate;
    });
    if (_store.usesServerData) await _loadDay();
  }

  Future<void> _openOrigin(AgendaItem item) async {
    if (_busy || _loading || _loadError) return;
    if (item.source == AgendaSource.habit ||
        item.habitId != null ||
        item.goalId == null) {
      await _edit(item);
      return;
    }
    final repository =
        widget.goalsRepository ??
        (_store is ApiAgendaStore ? _store.goals : null);
    if (repository == null) return;
    await _mutate(() async {
      final goal = await repository.loadGoal(item.goalId!);
      if (!mounted) return;
      if (goal == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('El objetivo ya no está disponible.')),
        );
        return;
      }
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => EunoraGoalEditorPage(
            repository: repository,
            messagesRepository: widget.messagesRepository,
            goal: goal,
            onTabSelected: (_) {},
          ),
        ),
      );
      if (mounted && _store.usesServerData) await _loadDay();
    });
  }

  Future<void> _toggle(AgendaItem item) async {
    if (_loading || _loadError) return;
    await _mutate(() => _store.toggleCompleted(item.id));
  }

  Future<void> _mutate(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await operation();
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) {
        final message =
            error is ApiException &&
                [
                  'habit_future_date',
                  'habit_completion_invalid',
                ].contains(error.code)
            ? error.message
            : 'No pudimos guardar el cambio de agenda. Intenta nuevamente.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showScheduledActivities() => setState(() => scheduled = true);

  void _showFlexibleActivities() => setState(() => scheduled = false);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF7FAF9),
    body: AgendaBackground(
      flipHorizontally: false,
      child: SafeArea(
        child: Column(
          children: [
            AgendaHeader(
              title: 'Mi día',
              subtitle: _formatSelectedDate(_selectedDate),
              // Reserva espacio para el título y la fecha en pantallas
              // estrechas, incluso cuando el texto del botón necesita saltos.
              trailing: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: _agendaScreenWidth(context) * 0.42,
                ),
                child: TextButton.icon(
                  key: const ValueKey('agenda_header_calendar'),
                  onPressed: _busy ? null : _chooseDate,
                  label: const Text('Elegir fecha'),
                  style: TextButton.styleFrom(
                    foregroundColor: EunoraTokens.purple600,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  icon: Image.asset(
                    'assets/icons/navigation/calendar.png',
                    width: 23,
                    height: 23,
                    color: EunoraTokens.purple600,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.calendar_month_outlined,
                      color: EunoraTokens.purple600,
                      size: 23,
                    ),
                  ),
                ),
              ),
            ),
            if (_loading || _busy) const LinearProgressIndicator(),
            if (_loadError)
              TextButton.icon(
                onPressed: _loadDay,
                icon: const Icon(Icons.refresh),
                label: const Text('No pudimos cargar este día. Reintentar'),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // En móviles compactos comprimimos solamente las separaciones,
                  // no las tarjetas ni la barra de navegación.
                  final compact = constraints.maxHeight < 650;
                  final shortGap = compact ? 5.0 : 12.0;
                  return SingleChildScrollView(
                    key: const ValueKey('agenda_scroll'),
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: _days(),
                        ),
                        SizedBox(height: compact ? 8 : 20),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: _tabs(),
                        ),
                        SizedBox(height: compact ? 6 : 14),
                        if (scheduled) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: _summary(),
                          ),
                          SizedBox(height: shortGap),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: _listHeader(),
                          ),
                        ] else ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Actividades sin horario',
                                        style: EunoraTypography
                                            .sectionTitleStyle
                                            .copyWith(color: _ink),
                                      ),
                                    ),
                                    if (_visible.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      _addButton(),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  'Elige cuándo hacerlas o complétalas cuando tengas un momento.',
                                  style: EunoraTypography.bodyStyle.copyWith(
                                    color: _subtle,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        SizedBox(height: compact ? 3 : 6),
                        if (_visible.isEmpty)
                          _emptyState()
                        else
                          for (final item in _visible)
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                scheduled ? 19 : 18,
                                0,
                                18,
                                scheduled ? 5 : 8,
                              ),
                              child: scheduled
                                  ? _AgendaItemCard(
                                      key: ValueKey(
                                        'agenda_activity_${item.id}',
                                      ),
                                      item: item,
                                      scheduled: scheduled,
                                      onToggle: () => _toggle(item),
                                      onEdit: () => _edit(item),
                                    )
                                  : _AgendaFlexibleCard(
                                      key: ValueKey(
                                        'agenda_activity_${item.id}',
                                      ),
                                      item: item,
                                      onComplete: () => _toggle(item),
                                      onPlan: () => _plan(item),
                                      onOpen: () => _openOrigin(item),
                                    ),
                            ),
                        if (!scheduled && _visible.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 18),
                            child: _AgendaFlexibleNotice(),
                          ),
                          const SizedBox(height: 18),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            EunoraBottomNav(
              selectedIndex: 0,
              onDestinationSelected: _selectTab,
            ),
          ],
        ),
      ),
    ),
  );
}
