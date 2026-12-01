import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/api/api_focus_sessions.dart';
import 'focus_timer_page.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../home/domain/home_dashboard.dart';
import '../../home/presentation/home_formatters.dart';
import '../../goals/domain/goals_data.dart';
import '../../goals/pages/analytics_goal_editor_page.dart';
import '../../goals/pages/analytics_goals_page.dart';
import '../domain/focus_overview.dart';
import '../domain/focus_repository.dart';
import '../domain/focus_preparation_repository.dart';
import '../domain/focus_task_completion_store.dart';
import '../presentation/focus_labels.dart';
import '../widgets/focus_canvas_viewport.dart';
import '../widgets/focus_activity_tile.dart';
import 'prepare_focus_page.dart';

part '../widgets/focus_page_widgets.dart';

/// Figma > 02 · Enfoque > 02.1 · Elegir actividad (nodo 1:292, 360x800).
/// Los datos se reciben vía FocusRepository; NO contiene valores demo fijos.
class EunoraFocusPage extends StatefulWidget {
  const EunoraFocusPage({
    super.key,
    required this.repository,
    required this.goalsRepository,
    this.sessions,
    required this.preparationRepository,
    this.taskCompletionStore,
    required this.onTabSelected,
    required this.onGoHome,
  });

  final FocusRepository repository;
  final GoalsRepository goalsRepository;
  final ApiFocusSessions? sessions;
  final FocusPreparationRepository preparationRepository;
  final FocusTaskCompletionStore? taskCompletionStore;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onGoHome;

  @override
  State<EunoraFocusPage> createState() => _EunoraFocusPageState();
}

class _EunoraFocusPageState extends State<EunoraFocusPage> {
  static const _ink = Color(0xFF102A31);
  static const _secondary = Color(0xFF667980);
  static const _green = Color(0xFF176B66);
  static const _border = Color(0xFFE4E9F0);

  FocusOverview? _overview;
  String? _chosenActivityId;
  bool _freeFocusSelected = false;
  bool _loading = true;
  bool _loadError = false;
  int _requestVersion = 0;

  @override
  void initState() {
    super.initState();
    _load(showLoading: false);
  }

  @override
  void didUpdateWidget(covariant EunoraFocusPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _overview = null;
      _chosenActivityId = null;
      _freeFocusSelected = false;
      _loading = true;
      _load(showLoading: false);
    }
  }

  Future<void> _load({bool showLoading = true}) async {
    final request = ++_requestVersion;
    if (showLoading) {
      setState(() {
        _loading = true;
        _loadError = false;
      });
    }
    try {
      await widget.sessions?.restore();
      final data = await widget.repository.loadOverview();
      if (!mounted || request != _requestVersion) return;
      setState(() {
        _overview = data;
        _loading = false;
        _loadError = false;
        if (_chosenActivityId != null &&
            !data.eligibleActivities.any((a) => a.id == _chosenActivityId)) {
          _chosenActivityId = null;
        }
      });
    } catch (_) {
      if (!mounted || request != _requestVersion) return;
      setState(() {
        _loading = false;
        _loadError = true;
      });
    }
  }

  void _notice(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(value), duration: const Duration(seconds: 2)),
      );
  }

  AgendaActivity? _selected(FocusOverview data) {
    if (_freeFocusSelected) return null;
    for (final activity in data.eligibleActivities) {
      if (activity.id == _chosenActivityId) return activity;
    }
    return data.suggestedActivity;
  }

  Future<void> _openGoals({bool create = false}) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => create
            ? EunoraGoalEditorPage(
                repository: widget.goalsRepository,
                onTabSelected: widget.onTabSelected,
              )
            : EunoraAnalyticsGoalsPage(
                repository: widget.goalsRepository,
                onTabSelected: widget.onTabSelected,
              ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _chooseActivity(FocusOverview overview) async {
    try {
      overview = await widget.repository.loadOverview();
    } catch (_) {
      if (mounted) {
        _notice('No pudimos cargar tus objetivos. Vuelve a intentar.');
      }
      return;
    }
    if (!mounted) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFFF7FAF9),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  'Elegir actividad de mi agenda',
                  style: EunoraTypography.sectionTitleStyle.copyWith(
                    color: _ink,
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * .60,
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: overview.eligibleActivities.length + 1,
                  itemBuilder: (context, index) {
                    if (index == overview.eligibleActivities.length) {
                      return ListTile(
                        title: const Text('Enfoque libre'),
                        onTap: () => Navigator.of(sheetContext).pop('__free__'),
                      );
                    }
                    final activity = overview.eligibleActivities[index];
                    return FocusActivityTile(
                      activity: activity,
                      activities: overview.eligibleActivities,
                      selected:
                          !_freeFocusSelected &&
                          activity.id ==
                              (_chosenActivityId ??
                                  overview.suggestedActivity?.id),
                      onTap: () => Navigator.of(sheetContext).pop(activity.id),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      _overview = overview;
      _freeFocusSelected = selected == '__free__';
      _chosenActivityId = _freeFocusSelected ? null : selected;
    });
  }

  Future<void> _prepare(
    AgendaActivity? activity,
    FocusOverview overview,
  ) async {
    _freeFocusSelected = activity == null;
    final updated = await Navigator.of(context).push<AgendaActivity?>(
      MaterialPageRoute(
        builder: (_) => EunoraPrepareFocusPage(
          sessions: widget.sessions,
          repository: widget.preparationRepository,
          taskCompletionStore: widget.taskCompletionStore,
          selectedActivity: activity,
          eligibleActivities: overview.eligibleActivities,
          activityRepository: widget.repository,
          onActivityChanged: (value) {
            if (!mounted) return;
            setState(() {
              _freeFocusSelected = value == null;
              _chosenActivityId = value?.id;
            });
          },
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
    if (!mounted) return;
    if (updated != null) setState(() => _chosenActivityId = updated.id);
    await _load();
  }

  Future<void> _recover() async {
    final sessions = widget.sessions!;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EunoraFocusTimerPage(
          plan: sessions.plan,
          progress: sessions.progress(),
          sessions: sessions,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Widget _recoveryButton() => FilledButton(
    onPressed: _recover,
    child: const Text('Recuperar sesión de foco'),
  );

  @override
  Widget build(BuildContext context) {
    if (_loading && _overview == null) {
      return const Scaffold(
        backgroundColor: Color(0xFFF7FAF9),
        body: SafeArea(
          child: Center(child: CircularProgressIndicator(color: _green)),
        ),
      );
    }
    if (_loadError) {
      return Scaffold(
        backgroundColor: const Color(0xFFF7FAF9),
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('No pudimos cargar Enfoque.'),
                if (widget.sessions?.recoverable == true) _recoveryButton(),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => _load(),
                  child: const Text('Reintentar'),
                ),
                TextButton(
                  onPressed: widget.onGoHome,
                  child: const Text('Volver a Inicio'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final overview = _overview;
    if (overview == null) return const SizedBox.shrink();
    final suggested = _selected(overview);

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF9),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Fondo oficial de Enfoque.
          // Se extiende detrás de la barra de estado.
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.20,
                child: Image.asset(
                  'assets/images/backgrounds/01_botanical_background_focus.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                ),
              ),
            ),
          ),

          // Contenido protegido por SafeArea.
          SafeArea(
            child: Column(
              children: [
                if (widget.sessions?.recoverable == true) _recoveryButton(),
                Expanded(
                  child: FocusCanvasViewport(
                    designHeight: 620,
                    child: _focusCanvas(overview, suggested),
                  ),
                ),
                SizedBox(
                  height: 56,
                  child: EunoraBottomNav(
                    selectedIndex: 1,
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
