import 'package:flutter/material.dart';

import '../features/analytics/domain/analytics_report.dart';

import '../features/agenda/agenda.dart';
import '../features/analytics/analytics.dart';
import '../features/focus/focus.dart';
import '../features/goals/goals.dart';
import '../features/habits/habits.dart';
import '../features/home/home.dart';
import '../features/intentions/intentions.dart';
import '../features/messages_interventions/messages_interventions.dart';
import '../features/messages_interventions/data/demo/defense_interventions_repository.dart';
import '../features/pause/pause.dart';
import '../features/profile/profile.dart';
import '../features/wellbeing/wellbeing.dart';
import 'app_dependencies.dart';
import '../core/api/api_settings.dart';
import '../core/api/api_interventions.dart';
import '../core/api/api_client.dart';
import '../core/api/local_content.dart' show isServerId;
import '../core/api/operations_page.dart';
import '../core/config/app_config.dart';
import '../core/reminders/android_reminders.dart';

/// Controlador de navegación entre Inicio, Enfoque y Analítica.
/// Las rutas secundarias se cierran antes de cambiar de pestaña para evitar
/// que una pantalla hija permanezca encima de la sección seleccionada.
class EunoraShell extends StatefulWidget {
  const EunoraShell({
    super.key,
    required this.dependencies,
    this.returnToPermissions = false,
    this.onNotificationReturnConsumed,
  });

  final AppDependencies dependencies;
  final bool returnToPermissions;
  final VoidCallback? onNotificationReturnConsumed;

  @override
  State<EunoraShell> createState() => _EunoraShellState();
}

class _EunoraShellState extends State<EunoraShell> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  String _analyticsSection = 'Resumen';
  String? _openInterventionId;
  bool _creatingDefense = false;
  FocusPreparationDraft _focusDraft = FocusPreparationDraft();

  @override
  void didUpdateWidget(covariant EunoraShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dependencies.focusPreparationRepository !=
        widget.dependencies.focusPreparationRepository) {
      _focusDraft = FocusPreparationDraft();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    AndroidReminders.channel.setMethodCallHandler((call) async {
      if (call.method == 'openReminder') {
        await _openReminderDestination();
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openReminderDestination();
    });
    _loadWellbeing();

    if (widget.returnToPermissions) {
      _selectedIndex = 3;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        final dependencies = widget.dependencies;
        final api = dependencies.api;
        widget.onNotificationReturnConsumed?.call();

        if (api == null) return;

        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => EunoraPrivacyPage(
              usagePermission: false,
              onUsagePermissionChanged: (_) {},
              settings: ApiSettings(api),
              usageCapture: dependencies.usageCapture,
              reminders: dependencies.reminders,
              privacy: dependencies.privacy,
              onTabSelected: _selectTab,
            ),
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AndroidReminders.channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _openReminderDestination();
    }
  }

  Future<void> _openReminderDestination() async {
    final api = widget.dependencies.api;
    final reminders = widget.dependencies.reminders;
    if (api == null || reminders == null || !mounted) return;

    try {
      final profile = await api.sessions.localProfileId();
      if (!mounted || profile == null || api.sessions.canStartNew) {
        return;
      }

      final result = await reminders.platform.invoke('takeOpen', {
        'owner': '${api.transport.baseUrl}#$profile',
      });

      if (!mounted ||
          await api.sessions.localProfileId() != profile ||
          api.sessions.canStartNew) {
        return;
      }
      if (!mounted) return;

      final kind = result['kind'];
      if (kind == 'defense_demo') {
        if (!AppConfig.defenseMode) return;
        final id = result['id'];
        if (id is! String || !isServerId(id)) return;
        final repository = DefenseInterventionsRepository(
          '${api.transport.baseUrl}#$profile',
        );
        final item = await repository.loadIntervention(id);
        if (!mounted ||
            await api.sessions.localProfileId() != profile ||
            !mounted) {
          return;
        }
        final response = result['response'];
        if (item.canRespondAt(DateTime.now()) &&
            (response == 'postponed' || response == 'dismissed')) {
          final action = response == 'postponed'
              ? EunoraInterventionStatus.postponed
              : EunoraInterventionStatus.dismissed;
          await repository.updateIntervention(
            item.copyWith(
              status: action,
              postponedUntil: response == 'postponed'
                  ? DateTime.now().add(const Duration(minutes: 10))
                  : null,
            ),
          );
          if (!mounted) return;
        }
        await _showIntervention(
          await repository.loadIntervention(id),
          repository,
          demo: true,
        );
        return;
      }
      if (kind == 'intervention') {
        final id = result['id'];
        if (id is! String || !isServerId(id)) return;
        final row = await api.request(
          'GET',
          'interventions/$id?deliverable_only=true&delivery_channel=in_app',
          expectedProfileId: profile,
        ) as Json;
        if (!mounted ||
            await api.sessions.localProfileId() != profile ||
            api.sessions.canStartNew ||
            !mounted) {
          return;
        }
        final delivery = row['delivery'];
        if (row['id'] != id ||
            delivery is! Map ||
            delivery['occurrence_key'] != result['occurrence']) {
          return;
        }
        final item = ApiInterventions(api).decode(row);
        final repository = widget.dependencies.messagesInterventionsRepository;
        final response = result['response'];
        if (response == 'postponed' || response == 'dismissed') {
          final action = response == 'postponed'
              ? EunoraInterventionStatus.postponed
              : EunoraInterventionStatus.dismissed;
          try {
            await repository.updateIntervention(
              item.copyWith(
                status: action,
                postponedUntil: action == EunoraInterventionStatus.postponed
                    ? DateTime.now().add(const Duration(minutes: 10))
                    : null,
              ),
            );
            if (!mounted ||
                await api.sessions.localProfileId() != profile ||
                api.sessions.canStartNew ||
                !mounted) {
              return;
            }
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  action == EunoraInterventionStatus.postponed
                      ? 'Sugerencia pospuesta por 10 minutos.'
                      : 'Sugerencia descartada.',
                ),
              ),
            );
            return;
          } catch (_) {
            // The existing detail can reconcile and retry the same journaled
            // response. Never display a success for an unconfirmed write.
            if (!mounted ||
                await api.sessions.localProfileId() != profile ||
                api.sessions.canStartNew ||
                !mounted) {
              return;
            }
          }
        } else if (response != null && response != 'open') {
          return;
        }
        await _showIntervention(
          item,
          widget.dependencies.messagesInterventionsRepository,
        );
        return;
      }
      if (kind != 'agenda' && kind != 'habit' && kind != 'goal') {
        return;
      }

      if (kind == 'agenda') {
        _selectTab(0);
        await _openAgenda();
      } else if (kind == 'habit') {
        _openAnalyticsSection('Progreso');
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (pageContext) => EunoraMisHabitosPage(
              repository: widget.dependencies.habitRepository,
              goalsRepository: widget.dependencies.goalsRepository,
              onTabSelected: _selectTab,
              onBack: () => Navigator.of(pageContext).pop(),
            ),
          ),
        );
      } else {
        _openAnalyticsSection('Progreso');
        await _openGoals();
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'El aviso ya no está disponible o no pudimos actualizarlo.',
          ),
        ),
      );
    }
  }

  Future<void> _loadWellbeing() async {
    if (!widget.dependencies.moodEnergyStore.persistent) return;
    try {
      await widget.dependencies.moodEnergyStore.load();
    } catch (_) {
      return;
    }
    if (mounted) setState(() {});
  }

  void _selectTab(int index) {
    if (index == 0 || index == 1 || index == 2 || index == 3) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      if (index == _selectedIndex) return;
      setState(() {
        _selectedIndex = index;
        if (index == 2) _analyticsSection = 'Resumen';
      });
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '${['Inicio', 'Enfoque', 'Analítica', 'Perfil'][index]}: '
              'pantalla pendiente.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
    }
  }

  void _openAnalyticsSection(String section) {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _selectedIndex = 2;
      _analyticsSection = section;
    });
  }

  Future<void> _openFocusTimes() async => _openAnalyticsSection('Tiempos');

  Future<void> _openWellbeing() async => _openAnalyticsSection('Bienestar');

  Widget _analyticsPage() => switch (_analyticsSection) {
    'Tiempos' => EunoraAnalyticsTimesPage(
      usageCapture: widget.dependencies.usageCapture,
      historyRepository:
          widget.dependencies.analyticsRepository is AnalyticsHistoryRepository
          ? widget.dependencies.analyticsRepository
                as AnalyticsHistoryRepository
          : null,
      isDemo:
          widget.dependencies.analyticsRepository is DemoAnalyticsRepository,
      onTabSelected: _selectTab,
      onSelectSection: _openAnalyticsSection,
      onBack: () => _selectTab(0),
    ),
    'Bienestar' => EunoraAnalyticsWellbeingPage(
      repository: widget.dependencies.wellbeingRepository,
      moodEnergyStore: widget.dependencies.moodEnergyStore,
      progressRepository: widget.dependencies.progressRepository,
      onTabSelected: _selectTab,
      onSelectSection: _openAnalyticsSection,
      onBack: () => _selectTab(0),
    ),
    'Progreso' => EunoraAnalyticsProgressPage(
      pauseExecutions: widget.dependencies.pauseExecutions,
      repository: widget.dependencies.progressRepository,
      goalsRepository: widget.dependencies.goalsRepository,
      homeRepository: widget.dependencies.homeRepository,
      habitRepository: widget.dependencies.habitRepository,
      messagesInterventionsRepository:
          widget.dependencies.messagesInterventionsRepository,
      onTabSelected: _selectTab,
      onSelectSection: _openAnalyticsSection,
      onBack: () => _selectTab(0),
    ),
    _ => _analyticsSummary(),
  };

  Future<void> _openGoals() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsGoalsPage(
          repository: widget.dependencies.goalsRepository,
          messagesRepository:
              widget.dependencies.messagesInterventionsRepository,
          homeRepository: widget.dependencies.homeRepository,
          onTabSelected: _selectTab,
        ),
      ),
    );
  }

  Future<void> _showIntervention(
    EunoraIntervention item,
    MessagesInterventionsRepository repository, {
    bool demo = false,
  }) async {
    if (!mounted || _openInterventionId == item.id) return;
    _openInterventionId = item.id;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => EunoraAnalyticsInterventionDetailPage(
            intervention: item,
            repository: repository,
            pauseExecutions: demo ? null : widget.dependencies.pauseExecutions,
            onTabSelected: _selectTab,
          ),
        ),
      );
    } finally {
      if (_openInterventionId == item.id) _openInterventionId = null;
    }
  }

  Future<void> _defenseDemo(IntentionSelection selection) async {
    if (!AppConfig.defenseMode) return;
    final api = widget.dependencies.api;
    final key = intentionPresetKey(selection.categoryId, selection.title);
    if (_creatingDefense || api == null || key == null) return;
    _creatingDefense = true;
    try {
      final profile = await api.sessions.localProfileId();
      if (!mounted) return;
      if (profile == null || api.sessions.canStartNew) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Abre una sesión de Eunora para usar la demostración.',
            ),
          ),
        );
        return;
      }
      final owner = '${api.transport.baseUrl}#$profile';
      final repository = DefenseInterventionsRepository(owner);
      final item = await repository.create(key);
      if (!mounted ||
          await api.sessions.localProfileId() != profile ||
          api.sessions.canStartNew ||
          !mounted) {
        return;
      }
      var posted = false;
      try {
        final result =
            await (widget.dependencies.reminders?.platform ??
                    const AndroidReminders())
                .invoke('defenseIntervention', {
                  'owner': owner,
                  'id': item.id,
                  'notification_copy': key,
                });
        posted = result['posted'] == true;
      } catch (_) {
        // Keep the detail closed if Android cannot publish the notice.
      }
      if (!mounted ||
          await api.sessions.localProfileId() != profile ||
          !mounted) {
        return;
      }
      if (!posted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos mostrar la notificación. Revisa los avisos de Eunora en tu teléfono.',
            ),
          ),
        );
      }
      // The notification's existing openReminder/takeOpen route is the only
      // entry point from this button into the demonstration detail.
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos crear la demostración. Inténtalo nuevamente.',
            ),
          ),
        );
      }
    } finally {
      _creatingDefense = false;
    }
  }

  Future<void> _openIntention() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EunoraMiIntencionPage(
          repository: widget.dependencies.intentionRepository,
          requestApi: widget.dependencies.api,
          onRequested: widget.dependencies.reminders?.changed,
          onDefenseDemo:
              AppConfig.defenseMode && widget.dependencies.api != null
              ? _defenseDemo
              : null,
          syncExistingUsage:
              widget.dependencies.usageCapture?.uploader?.refresh,
        ),
      ),
    );
  }

  Future<void> _openAgenda() async {
    try {
      if (!widget.dependencies.agendaStore.usesServerData) {
        await widget.dependencies.agendaStore.load();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos cargar tu agenda. Intenta nuevamente.'),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAgendaPage(
          onTabSelected: _selectTab,
          store: widget.dependencies.agendaStore,
          messagesRepository:
              widget.dependencies.messagesInterventionsRepository,
          goalsRepository: widget.dependencies.goalsRepository,
        ),
      ),
    );
  }

  Future<void> _openPause() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraPauseCatalogPage(
          api: widget.dependencies.pauseExecutions,
          focusSessionId: widget.dependencies.focusSessions?.activeServerId,
        ),
      ),
    );
  }

  Future<void> _openInterventionsHistory() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsInterventionsPage(
          pauseExecutions: widget.dependencies.pauseExecutions,
          repository: widget.dependencies.messagesInterventionsRepository,
          onTabSelected: _selectTab,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // At the shell root, Android Back returns to Inicio instead of closing
    // the app from Enfoque, Analítica or Perfil. Child routes still pop first.
    canPop: _selectedIndex == 0,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _selectedIndex != 0) _selectTab(0);
    },
    child: Stack(
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) =>
              FadeTransition(opacity: animation, child: child),
          child: KeyedSubtree(key: ValueKey(_selectedIndex), child: _page()),
        ),
        if (widget.dependencies.api?.operations case final operations?)
          Positioned(
            left: 16,
            right: 16,
            bottom: 140,
            child: OperationStatus(operations: operations),
          ),
      ],
    ),
  );

  Widget _analyticsSummary() => EunoraAnalyticsPage(
    pauseExecutions: widget.dependencies.pauseExecutions,
    usageCapture: widget.dependencies.usageCapture,
    repository: widget.dependencies.analyticsRepository,
    goalsRepository: widget.dependencies.goalsRepository,
    progressRepository: widget.dependencies.progressRepository,
    homeRepository: widget.dependencies.homeRepository,
    habitRepository: widget.dependencies.habitRepository,
    messagesInterventionsRepository:
        widget.dependencies.messagesInterventionsRepository,
    wellbeingRepository: widget.dependencies.wellbeingRepository,
    moodEnergyStore: widget.dependencies.moodEnergyStore,
    onTabSelected: _selectTab,
    onSelectSection: _openAnalyticsSection,
  );

  Widget _page() => switch (_selectedIndex) {
    1 => EunoraFocusPage(
      sessions: widget.dependencies.focusSessions,
      repository: widget.dependencies.focusRepository,
      goalsRepository: widget.dependencies.goalsRepository,
      messagesRepository: widget.dependencies.messagesInterventionsRepository,
      preparationRepository: widget.dependencies.focusPreparationRepository,
      preparationDraft: _focusDraft,
      taskCompletionStore: widget.dependencies.taskCompletionStore,
      onTabSelected: _selectTab,
      onGoHome: () => _selectTab(0),
    ),
    2 => _analyticsPage(),
    3 => EunoraProfilePage(
      historyRepository:
          widget.dependencies.analyticsRepository is AnalyticsHistoryRepository
          ? widget.dependencies.analyticsRepository
                as AnalyticsHistoryRepository
          : null,
      usageCapture: widget.dependencies.usageCapture,
      reminders: widget.dependencies.reminders,
      privacy: widget.dependencies.privacy,
      api: widget.dependencies.api,
      sessions: widget.dependencies.api?.sessions,
      onTabSelected: _selectTab,
      userStore: widget.dependencies.userStore,
      onOpenInterventionsHistory: _openInterventionsHistory,
    ),
    _ => EunoraHomePage(
      contextSupport: widget.dependencies.contextSupport,
      repository: widget.dependencies.homeRepository,
      agendaStore: widget.dependencies.api == null
          ? widget.dependencies.agendaStore
          : null,
      onTabSelected: _selectTab,
      onOpenFocusTimes: _openFocusTimes,
      onOpenMoodEnergy: _openWellbeing,
      moodEnergyStore: widget.dependencies.moodEnergyStore,
      userStore: widget.dependencies.userStore,
      onOpenGoals: _openGoals,
      goalsRepository: widget.dependencies.goalsRepository,
      onOpenAgenda: _openAgenda,
      onOpenPause: _openPause,
      onOpenIntention: _openIntention,
      onOpenHabits: () async {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (pageContext) => EunoraMisHabitosPage(
              repository: widget.dependencies.habitRepository,
              goalsRepository: widget.dependencies.goalsRepository,
              onTabSelected: _selectTab,
              onBack: () => Navigator.of(pageContext).pop(),
            ),
          ),
        );
      },
    ),
  };
}
