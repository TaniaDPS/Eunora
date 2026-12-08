import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/api/api_client.dart';
import '../../../core/theme/eunora_tokens.dart';
import '../../auth/auth.dart';
import '../../goals/domain/goals_data.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../../wellbeing/wellbeing.dart';
import '../domain/home_dashboard.dart';
import '../domain/home_repository.dart';
import '../presentation/home_formatters.dart';
import '../../agenda/agenda.dart';
import '../../messages_interventions/domain/context_support.dart';

part '../widgets/home_dashboard_widgets.dart';

/// Figma: App Screens > 01 · Inicio / Mi día (nodo 1:329, 360×800).
/// Toda la información del usuario llega por [HomeRepository]. La UI no conoce
/// datos de demostración ni construye respuestas del backend.
class EunoraHomePage extends StatefulWidget {
  const EunoraHomePage({
    super.key,
    required this.repository,
    this.onTabSelected,
    this.onOpenHabits,
    this.onOpenFocusTimes,
    this.onOpenMoodEnergy,
    this.moodEnergyStore,
    this.userStore,
    this.onOpenGoals,
    this.goalsRepository,
    this.onOpenAgenda,
    this.onOpenPause,
    this.onOpenIntention,
    this.agendaStore,
    this.contextSupport,
  });

  final HomeRepository repository;
  final ValueChanged<int>? onTabSelected;
  final Future<void> Function()? onOpenHabits;
  final Future<void> Function()? onOpenFocusTimes;
  final Future<void> Function()? onOpenMoodEnergy;
  final MoodEnergyStore? moodEnergyStore;
  final EunoraUserStore? userStore;
  final Future<void> Function()? onOpenGoals;
  final GoalsRepository? goalsRepository;
  final Future<void> Function()? onOpenAgenda;
  final Future<void> Function()? onOpenPause;
  final Future<void> Function()? onOpenIntention;
  final AgendaSessionStore? agendaStore;
  final ContextSupportRepository? contextSupport;

  @override
  State<EunoraHomePage> createState() => _EunoraHomePageState();
}

class _EunoraHomePageState extends State<EunoraHomePage>
    with WidgetsBindingObserver {
  static const _ink = Color(0xFF102A31);
  static const _secondary = Color(0xFF667980);
  static const _green = Color(0xFF176B66);
  static const _border = Color(0xFFE4E9F0);
  static const _imageDir = 'assets/images/inicio/';

  String? _homeMessage;
  int _messageRequest = 0;
  HomeDashboard? _dashboard;
  bool _loading = true;
  bool _loadFailed = false;
  int _requestVersion = 0;
  int _goalRequest = 0;
  int? _activeGoals;
  final Set<String> _savingActivityIds = <String>{};

  String _homeIdForAgendaId(String id) {
    return switch (id) {
      'morning' => 'demo-rutina',
      'project' => 'demo-proyecto',
      'meeting' => 'demo-reunion',
      'lunch' => 'demo-almuerzo',
      _ => id,
    };
  }

  String _agendaIdForHomeId(String id) {
    return switch (id) {
      'demo-rutina' => 'morning',
      'demo-proyecto' => 'project',
      'demo-reunion' => 'meeting',
      'demo-almuerzo' => 'lunch',
      _ => id,
    };
  }

  List<AgendaActivity> _activitiesForHome(HomeDashboard dashboard) {
    final store = widget.agendaStore;

    if (store == null || store.usesServerData) {
      return [...dashboard.activities]
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    }

    const initialDemoIds = {
      'morning',
      'project',
      'meeting',
      'lunch',
      'book',
      'room',
      'walk',
    };

    final dashboardIds = dashboard.activities
        .map((activity) => activity.id)
        .toSet();

    final day = DateUtils.dateOnly(dashboard.date);

    // Inicio muestra únicamente actividades cuya fecha corresponde
    // al día actual del dashboard. Los registros antiguos sin fecha
    // se consideran del día de hoy para mantener compatibilidad.

    final selectedDayItems = store.items.where((item) {
      final itemDate = DateUtils.dateOnly(item.scheduledDate ?? dashboard.date);

      // Las actividades demo deben respetar la fecha
      // del HomeRepository, aunque tengan otra fecha inicial.
      final isInitialDemo =
          initialDemoIds.contains(item.id) &&
          dashboardIds.contains(_homeIdForAgendaId(item.id));

      return DateUtils.isSameDay(itemDate, day) || isInitialDemo;
    });

    // Solo mostrar las actividades iniciales que también
    // existen en HomeRepository, o actividades creadas por el usuario.
    final visibleItems = selectedDayItems.where((item) {
      if (item.source == AgendaSource.unplannedTask) return false;
      final homeId = _homeIdForAgendaId(item.id);

      return dashboardIds.contains(homeId) || !initialDemoIds.contains(item.id);
    });

    final agendaActivities = visibleItems.map((item) {
      final time = item.time;

      final startsAt = time == null
          ? DateTime(day.year, day.month, day.day, 23, 59)
          : DateTime(day.year, day.month, day.day, time.hour, time.minute);

      return AgendaActivity(
        id: _homeIdForAgendaId(item.id),
        startsAt: startsAt,
        title: item.title,
        category: item.source == AgendaSource.habit
            ? AgendaCategory.habits
            : switch (item.kind) {
                AgendaActivityKind.personal => AgendaCategory.personal,
                AgendaActivityKind.study => AgendaCategory.study,
                AgendaActivityKind.wellbeing => AgendaCategory.wellbeing,
                AgendaActivityKind.work => AgendaCategory.work,
                AgendaActivityKind.other => AgendaCategory.other,
              },
        completed: item.completed,
        hasFixedTime: time != null,
        isAgendaItem: item.source != AgendaSource.habit,
      );
    }).toList();

    final habits = dashboard.activities
        .where((activity) => activity.id.startsWith('habit:'))
        .toList();

    return {
      for (final activity in [...habits, ...agendaActivities])
        activity.id: activity,
    }.values.toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.contextSupport?.addListener(_reloadHomeMessage);
    widget.userStore?.addListener(_handleUserChanged);
    widget.agendaStore?.addListener(_handleAgendaChanged);
    widget.goalsRepository?.addListener(_loadGoalCount);
    _loadToday(showLoading: false);
  }

  @override
  void dispose() {
    widget.contextSupport?.removeListener(_reloadHomeMessage);
    widget.userStore?.removeListener(_handleUserChanged);
    widget.agendaStore?.removeListener(_handleAgendaChanged);
    widget.goalsRepository?.removeListener(_loadGoalCount);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadToday(showLoading: false);
    }
  }

  @override
  void didUpdateWidget(covariant EunoraHomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contextSupport != widget.contextSupport) {
      oldWidget.contextSupport?.removeListener(_reloadHomeMessage);
      widget.contextSupport?.addListener(_reloadHomeMessage);
      _reloadHomeMessage();
    }
    if (oldWidget.userStore != widget.userStore) {
      oldWidget.userStore?.removeListener(_handleUserChanged);
      widget.userStore?.addListener(_handleUserChanged);
    }
    if (oldWidget.goalsRepository != widget.goalsRepository) {
      oldWidget.goalsRepository?.removeListener(_loadGoalCount);
      widget.goalsRepository?.addListener(_loadGoalCount);
      _activeGoals = null;
      _loadGoalCount();
    }
    if (oldWidget.repository != widget.repository) {
      _dashboard = null;
      _loading = true;
      _loadFailed = false;
      _loadToday(showLoading: false);
    }
    if (oldWidget.agendaStore != widget.agendaStore) {
      oldWidget.agendaStore?.removeListener(_handleAgendaChanged);
      widget.agendaStore?.addListener(_handleAgendaChanged);
    }
  }

  Future<void> _reloadHomeMessage({bool preserveCurrent = false}) async {
    final request = ++_messageRequest;
    if (mounted && !preserveCurrent) {
      setState(() => _homeMessage = null);
    }
    try {
      final result = await widget.contextSupport?.loadHome();
      if (mounted && request == _messageRequest) {
        setState(() => _homeMessage = result?.message);
      }
    } catch (_) {
      if (mounted && request == _messageRequest) {
        setState(() => _homeMessage = null);
      }
    }
  }

  Future<void> _refreshHome() async {
    await _loadToday(showLoading: false);
    await _loadGoalCount();
  }

  void _handleUserChanged() {
    if (mounted) setState(() {});
  }

  void _handleAgendaChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadGoalCount() async {
    final request = ++_goalRequest;
    final repository = widget.goalsRepository;
    int? count;
    try {
      if (repository != null) {
        count = await repository.countActiveGoals();
      }
    } catch (_) {
      // A missing count must not look like zero or prevent Home loading.
    }
    if (!mounted || request != _goalRequest) return;
    setState(() => _activeGoals = count);
  }

  Future<void> _loadToday({bool showLoading = true}) async {
    _loadGoalCount();
    final requestVersion = ++_requestVersion;
    final repository = widget.repository;
    if (showLoading) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      final dashboard = await repository.loadToday();
      if (!mounted || requestVersion != _requestVersion) return;
      setState(() {
        _dashboard = dashboard;
        _loading = false;
        _loadFailed = false;
      });
      await _reloadHomeMessage(preserveCurrent: true);
    } catch (_) {
      if (!mounted || requestVersion != _requestVersion) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _openHabits() async {
    final open = widget.onOpenHabits;
    if (open == null) return;
    await open();
    if (!mounted) return;
    await _loadToday(showLoading: false);
  }

  // Al regresar de las pantallas de Analítica, también se recuperan los
  // cambios de hábitos hechos desde Progreso -> Mis hábitos.
  Future<void> _openFocusTimes() async {
    final open = widget.onOpenFocusTimes;
    if (open == null) return;
    await open();
    if (!mounted) return;
    await _loadToday(showLoading: false);
  }

  Future<void> _openGoals() async {
    final open = widget.onOpenGoals;
    if (open == null) return;
    await open();
    if (!mounted) return;
    await _loadToday(showLoading: false);
  }

  Future<void> _openMoodEnergy() async {
    final open = widget.onOpenMoodEnergy;
    if (open == null) return;
    await open();
    if (mounted) await _loadToday(showLoading: false);
  }

  Future<void> _openAgenda() async {
    await widget.onOpenAgenda?.call();
    if (mounted) await _loadToday(showLoading: false);
  }

  Future<void> _openIntention() async {
    final open = widget.onOpenIntention;
    if (open == null) return;
    await open();
    if (mounted) await _loadToday(showLoading: false);
  }

  Future<void> _openPause() async {
    await widget.onOpenPause?.call();
  }

  Future<void> _toggleActivity(AgendaActivity activity) async {
    if (_savingActivityIds.contains(activity.id)) return;

    setState(() {
      _savingActivityIds.add(activity.id);
    });

    try {
      // Obtener el estado actualizado del día actual.
      final current = await widget.repository.loadToday();

      if (!mounted) return;

      final matching = current.activities
          .where((candidate) => candidate.id == activity.id)
          .toList();

      // Buscar también la actividad en Agenda.
      final store = widget.agendaStore;
      final agendaId = _agendaIdForHomeId(activity.id);

      AgendaItem? agendaItem;

      if (store != null) {
        for (final item in store.items) {
          if (item.id == agendaId) {
            agendaItem = item;
            break;
          }
        }
      }

      // Si no existe en ninguno de los dos repositorios,
      // no hay nada que actualizar.
      if (matching.isEmpty && agendaItem == null) return;

      // Determinar el nuevo estado utilizando los datos actuales.
      late final bool nextCompleted;

      if (matching.isNotEmpty) {
        nextCompleted = !matching.first.completed;
      } else if (agendaItem != null) {
        nextCompleted = !agendaItem.completed;
      } else {
        return;
      }

      // Actualizar HomeRepository.
      if (matching.isNotEmpty) {
        await widget.repository.setActivityCompleted(
          activityId: activity.id,
          completed: nextCompleted,
        );
      }

      if (!mounted) return;

      // Actualizar AgendaSessionStore.
      if (store != null && !store.usesServerData && agendaItem != null) {
        await store.update(agendaItem.copyWith(completed: nextCompleted));
      }

      // Recargar Inicio con los datos actualizados.
      final updated = await widget.repository.loadToday();

      if (!mounted) return;

      setState(() {
        _dashboard = updated;
      });
    } catch (error) {
      if (!mounted) return;

      _notice(
        error is ApiException &&
                [
                  'habit_future_date',
                  'habit_completion_invalid',
                ].contains(error.code)
            ? error.message
            : 'No fue posible actualizar esta actividad.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _savingActivityIds.remove(activity.id);
        });
      }
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  void _unavailable(String screen) =>
      _notice('$screen: pantalla por implementar en la siguiente etapa.');

  void _selectTab(int index) {
    if (widget.onTabSelected != null) {
      widget.onTabSelected!(index);
    } else if (index != 0) {
      _unavailable(['Inicio', 'Enfoque', 'Analítica', 'Perfil'][index]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _dashboard == null) {
      return const Scaffold(
        backgroundColor: Color(0xFFF7FAF9),
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: _green),
                SizedBox(height: 16),
                Text('Cargando tu día...'),
              ],
            ),
          ),
        ),
      );
    }

    if (_loadFailed) {
      return Scaffold(
        backgroundColor: const Color(0xFFF7FAF9),
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('No pudimos cargar tu día.'),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => _loadToday(),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final dashboard = _dashboard;
    if (dashboard == null) return const SizedBox.shrink();
    final activities = _activitiesForHome(dashboard);

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF9),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Fondo de Inicio, extendido detrás de la barra de estado.
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.32,
                child: Transform.translate(
                  // Sube el paisaje para que las montañas acompañen el
                  // mensaje principal, manteniendo el fondo cubierto.
                  offset: const Offset(0, -200),
                  child: Transform.scale(
                    scale: 1.35,
                    alignment: Alignment.topCenter,
                    child: Image.asset(
                      'assets/images/backgrounds/serene_background_home.png',
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // El contenido sigue respetando las zonas seguras.
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final scale = width / 360;
                Widget canvas(String? contextualMessage) {
                  final message = _intentionMessage(
                    dashboard.currentIntention,
                    contextualMessage,
                  );
                  final intentionHeight = _intentionCardHeight(
                    context,
                    dashboard.currentIntention,
                    message,
                  );
                  final canvasHeight =
                      (activities.isEmpty
                          ? 549.0
                          : 445.0 + activities.length * 54.0 + 22.0) +
                      intentionHeight -
                      96;
                  return SizedBox(
                    width: width,
                    height: canvasHeight * scale,
                    child: FittedBox(
                      fit: BoxFit.fill,
                      child: SizedBox(
                        width: 360,
                        height: canvasHeight,
                        child: _homeCanvas(
                          dashboard,
                          activities,
                          intentionHeight,
                          message,
                        ),
                      ),
                    ),
                  );
                }

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Column(
                      children: [
                        Expanded(
                          child: RefreshIndicator(
                            color: _green,
                            onRefresh: _refreshHome,
                            child: SingleChildScrollView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: ClampingScrollPhysics(),
                              ),
                              child: canvas(_homeMessage),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 56,
                          child: EunoraBottomNav(
                            selectedIndex: 0,
                            onDestinationSelected: _selectTab,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
