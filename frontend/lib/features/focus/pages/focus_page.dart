import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/api/api_focus_sessions.dart';
import 'focus_timer_page.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../../shared/widgets/eunora_loading_indicator.dart';
import '../../home/domain/home_dashboard.dart';
import '../../home/presentation/home_formatters.dart';
import '../../goals/domain/goals_data.dart';
import '../../messages_interventions/domain/messages_interventions.dart';
import '../../goals/pages/analytics_goal_editor_page.dart';
import '../../goals/pages/analytics_goals_page.dart';
import '../domain/focus_overview.dart';
import '../domain/focus_repository.dart';
import '../domain/focus_preparation_repository.dart';
import '../domain/focus_task_completion_store.dart';
import '../presentation/focus_labels.dart';
import '../widgets/focus_canvas_viewport.dart';
import '../widgets/focus_activity_picker.dart';
import 'prepare_focus_page.dart';

part '../widgets/focus_page_widgets.dart';

/// Figma > 02 · Enfoque > 02.1 · Elegir actividad (nodo 1:292, 360x800).
/// Los datos se reciben vía FocusRepository; NO contiene valores demo fijos.
class EunoraFocusPage extends StatefulWidget {
  const EunoraFocusPage({
    super.key,
    required this.repository,
    required this.goalsRepository,
    this.messagesRepository,
    this.preparationDraft,
    this.sessions,
    required this.preparationRepository,
    this.taskCompletionStore,
    required this.onTabSelected,
    required this.onGoHome,
  });

  final FocusRepository repository;
  final GoalsRepository goalsRepository;
  final MessagesInterventionsRepository? messagesRepository;
  final FocusPreparationDraft? preparationDraft;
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
  bool _choosingActivity = false;
  int _requestVersion = 0;
  late FocusPreparationDraft _preparationDraft;

  @override
  void initState() {
    super.initState();
    _preparationDraft = widget.preparationDraft ?? FocusPreparationDraft();
    _chosenActivityId = _preparationDraft.activityId;
    _freeFocusSelected = _preparationDraft.free;
    _load(showLoading: false);
  }

  @override
  void didUpdateWidget(covariant EunoraFocusPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.preparationDraft != widget.preparationDraft) {
      _preparationDraft = widget.preparationDraft ?? FocusPreparationDraft();
      _overview = null;
      _chosenActivityId = null;
      _freeFocusSelected = false;
      _loading = true;
      _loadError = false;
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
            !data.eligibleActivities.any(
              (a) =>
                  a.id == _chosenActivityId &&
                  !a.completed &&
                  a.title.trim().isNotEmpty,
            )) {
          _chosenActivityId = null;
          _preparationDraft.activityId = null;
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

  AgendaActivity? _selected(FocusOverview data) {
    if (_freeFocusSelected) return null;
    for (final activity in data.eligibleActivities) {
      if (activity.id == _chosenActivityId &&
          !activity.completed &&
          activity.id.trim().isNotEmpty &&
          activity.title.trim().isNotEmpty) {
        return activity;
      }
    }
    return data.suggestedActivity;
  }

  Future<void> _openGoals({bool create = false}) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => create
            ? EunoraGoalEditorPage(
                repository: widget.goalsRepository,
                messagesRepository: widget.messagesRepository,
                onTabSelected: widget.onTabSelected,
              )
            : EunoraAnalyticsGoalsPage(
                repository: widget.goalsRepository,
                messagesRepository: widget.messagesRepository,
                onTabSelected: widget.onTabSelected,
              ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _chooseActivity(FocusOverview overview) async {
    if (_choosingActivity) return;
    _choosingActivity = true;
    try {
      final selected = await showFocusActivityPicker(
        context: context,
        load: widget.repository.loadOverview,
        selectedId: _selected(overview)?.id,
      );
      if (!mounted || selected == null) return;
      // La elección confirmada incluye una consulta más reciente.
      _requestVersion++;
      setState(() {
        _overview = selected.overview;
        _loading = false;
        _loadError = false;
        _freeFocusSelected = false;
        _chosenActivityId = selected.activity.id;
        _preparationDraft.activityId = selected.activity.id;
        _preparationDraft.free = false;
      });
    } finally {
      _choosingActivity = false;
    }
  }

  Future<void> _prepare(
    AgendaActivity? activity,
    FocusOverview overview,
  ) async {
    _freeFocusSelected = activity == null;
    _chosenActivityId = activity?.id;
    _preparationDraft.activityId = activity?.id;
    _preparationDraft.free = activity == null;
    final updated = await Navigator.of(context).push<AgendaActivity?>(
      MaterialPageRoute(
        builder: (_) => EunoraPrepareFocusPage(
          sessions: widget.sessions,
          repository: widget.preparationRepository,
          messagesRepository: widget.messagesRepository,
          draft: _preparationDraft,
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
    // El fallo de una consulta de sugerencias no bloquea la preparación libre.
    final overview = _overview ?? FocusOverview(eligibleActivities: const []);
    final suggested = _loading || _loadError ? null : _selected(overview);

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
