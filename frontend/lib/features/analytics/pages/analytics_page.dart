import '../../../app/analytics_destinations.dart';

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../domain/analytics_repository.dart';
import '../domain/analytics_report.dart';
import '../../../core/usage/usage_capture_controller.dart';
import '../domain/analytics_summary.dart';
import 'analytics_times_page.dart';
import '../../goals/pages/analytics_progress_page.dart';
import '../../goals/domain/progress_data.dart';
import '../../goals/domain/goals_data.dart';
import '../../home/domain/home_repository.dart';
import '../../habits/domain/habit_repository.dart';
import '../../messages_interventions/domain/messages_interventions.dart';
import '../../wellbeing/wellbeing.dart';
import '../widgets/analytics_section_header.dart';
import '../../../core/api/api_pause_executions.dart';
import '../../goals/pages/analytics_goals_page.dart';
import '../../messages_interventions/pages/analytics_interventions_page.dart';
import '../../../core/theme/eunora_tokens.dart';

part '../widgets/analytics_page_widgets.dart';

/// Pantalla Figma 03.1 · Estadísticas · Resumen (360 × 800 de referencia).
/// El tamaño del contenido determina el scroll: sin alturas vacías ni fondos
/// que se estiren al expandirse tarjetas o textos accesibles.
class EunoraAnalyticsPage extends StatefulWidget {
  const EunoraAnalyticsPage({
    super.key,
    required this.repository,
    required this.onTabSelected,
    this.goalsRepository,
    this.progressRepository,
    this.homeRepository,
    this.habitRepository,
    this.messagesInterventionsRepository,
    this.wellbeingRepository,
    this.moodEnergyStore,
    this.usageCapture,
    this.pauseExecutions,
    this.onSelectSection,
  });

  final AnalyticsRepository repository;
  final ValueChanged<int> onTabSelected;
  final ValueChanged<String>? onSelectSection;
  final GoalsRepository? goalsRepository;
  final ProgressRepository? progressRepository;
  final HomeRepository? homeRepository;
  final HabitRepository? habitRepository;
  final MessagesInterventionsRepository? messagesInterventionsRepository;
  final WellbeingRepository? wellbeingRepository;
  final MoodEnergyStore? moodEnergyStore;
  final UsageCaptureController? usageCapture;
  final ApiPauseExecutions? pauseExecutions;

  @override
  State<EunoraAnalyticsPage> createState() => _EunoraAnalyticsPageState();
}

class _EunoraAnalyticsPageState extends State<EunoraAnalyticsPage> {
  static const _bg = Color(0xFFF7FAF9);
  static const _ink = Color(0xFF102A31);
  static const _muted = Color(0xFF667980);
  static const _teal = Color(0xFF176B66);
  static const _border = Color(0xFFE4E9F0);

  AnalyticsSummary? _summary;
  List<AnalyticsPattern>? _summaryPatterns;
  bool _loading = true;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant EunoraAnalyticsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
      _summaryPatterns = null;
    });
    try {
      final summary = await widget.repository.loadSummary();
      var patterns = summary.patterns;
      // La tarjeta de Resumen puede aprovechar los registros reales de
      // bienestar para mostrar patrones adicionales. Esto queda limitado a
      // esta pantalla; el detalle conserva su propio flujo de carga.
      if (!summary.isDemo && widget.wellbeingRepository != null) {
        try {
          final records = await widget.wellbeingRepository!.loadRecords();
          final derived = WellbeingAnalysis(records)
              .patterns(records)
              .map(_toAnalyticsPattern)
              .toList();
          patterns = _mergePatterns(patterns, derived);
        } catch (_) {
          // Las métricas principales siguen siendo útiles aunque el historial
          // de bienestar no esté disponible en este momento.
        }
      }
      if (!mounted || request != _request) return;
      setState(() {
        _summary = summary;
        _summaryPatterns = patterns;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  AnalyticsPattern _toAnalyticsPattern(WellbeingPattern pattern) =>
      AnalyticsPattern(
        id: pattern.id,
        title: pattern.title,
        description: pattern.description,
        iconAsset: pattern.iconAsset,
      );

  List<AnalyticsPattern> _mergePatterns(
    List<AnalyticsPattern> base,
    List<AnalyticsPattern> derived,
  ) {
    final merged = <String, AnalyticsPattern>{
      for (final pattern in base) pattern.id: pattern,
    };
    for (final pattern in derived) {
      // La API y el análisis de bienestar nombran de forma distinta el
      // mismo patrón horario; evita mostrarlo dos veces en el resumen.
      if (pattern.id == 'best-focus-hours' &&
          merged.containsKey('focus-time-of-day')) {
        continue;
      }
      merged.putIfAbsent(pattern.id, () => pattern);
    }
    return merged.values.toList(growable: false);
  }

  Future<void> _openGoals() async {
    final repository = widget.goalsRepository;
    if (repository == null) {
      _openProgress();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsGoalsPage(
          repository: repository,
          homeRepository: widget.homeRepository,
          messagesRepository: widget.messagesInterventionsRepository,
          onTabSelected: _selectFromDetail,
        ),
      ),
    );
    if (mounted) await _load();
  }

  void _selectFromDetail(int index) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    widget.onTabSelected(index);
  }

  Future<void> _openHistory(int initialFilter) async {
    final repository = widget.messagesInterventionsRepository;
    if (repository == null) {
      _openProgress();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsInterventionsPage(
          repository: repository,
          pauseExecutions: widget.pauseExecutions,
          initialFilter: initialFilter,
          onTabSelected: _selectFromDetail,
        ),
      ),
    );
    if (mounted) await _load();
  }

  void _openTimes() {
    if (widget.onSelectSection != null) {
      widget.onSelectSection!('Tiempos');
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsTimesPage(
          usageCapture: widget.usageCapture,
          progressRepository: _progressRepository,
          wellbeingRepository: _wellbeingRepository,
          historyRepository: widget.repository is AnalyticsHistoryRepository
              ? widget.repository as AnalyticsHistoryRepository
              : null,
          isDemo: _summary?.isDemo ?? false,
          onTabSelected: (index) {
            Navigator.of(context).popUntil((route) => route.isFirst);
            widget.onTabSelected(index);
          },
          onSelectSection: (tab) {
            if (tab == 'Resumen') {
              Navigator.of(context).popUntil((route) => route.isFirst);
            } else if (tab == 'Bienestar') {
              _openWellbeing();
            } else if (tab == 'Progreso') {
              _openProgress();
            } else {
              _comingSoon(tab);
            }
          },
        ),
      ),
    );
  }

  WellbeingRepository get _wellbeingRepository =>
      widget.wellbeingRepository ??
      AnalyticsDestinations.wellbeing(_summary?.isDemo ?? false);

  ProgressRepository get _progressRepository =>
      widget.progressRepository ??
      AnalyticsDestinations.progress(_summary?.isDemo ?? false);

  void _openProgress() {
    if (widget.onSelectSection != null) {
      widget.onSelectSection!('Progreso');
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsProgressPage(
          repository: _progressRepository,
          pauseExecutions: widget.pauseExecutions,
          goalsRepository: widget.goalsRepository,
          homeRepository: widget.homeRepository,
          habitRepository: widget.habitRepository,
          messagesInterventionsRepository:
              widget.messagesInterventionsRepository,
          onTabSelected: (index) {
            Navigator.of(context).popUntil((route) => route.isFirst);
            widget.onTabSelected(index);
          },
          onSelectSection: (tab) {
            Navigator.of(context).popUntil((route) => route.isFirst);
            if (tab == 'Tiempos') {
              _openTimes();
            } else if (tab == 'Bienestar') {
              _openWellbeing();
            }
          },
        ),
      ),
    );
  }

  void _openWellbeing() {
    if (widget.onSelectSection != null) {
      widget.onSelectSection!('Bienestar');
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsWellbeingPage(
          repository: _wellbeingRepository,
          progressRepository: _progressRepository,
          moodEnergyStore: widget.moodEnergyStore,
          onTabSelected: (index) {
            Navigator.of(context).popUntil((route) => route.isFirst);
            widget.onTabSelected(index);
          },
          onSelectSection: (tab) {
            if (tab == 'Resumen') {
              Navigator.of(context).popUntil((route) => route.isFirst);
            } else if (tab == 'Tiempos') {
              Navigator.of(context).popUntil((route) => route.isFirst);
              _openTimes();
            } else if (tab == 'Progreso') {
              _openProgress();
            } else {
              _comingSoon(tab);
            }
          },
        ),
      ),
    );
  }

  void _comingSoon(String screen) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$screen: disponible en una próxima pantalla.'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _bg,
    body: Stack(
      fit: StackFit.expand,
      children: [
        // Fondo extendido detrás de la barra de estado.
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

        // Degradado suave hacia el fondo claro de Eunora.
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55, 0.85, 1.0],
                  colors: [
                    _bg.withValues(alpha: 0.10),
                    _bg.withValues(alpha: 0.0),
                    _bg.withValues(alpha: 0.85),
                    _bg,
                  ],
                ),
              ),
            ),
          ),
        ),

        // Contenido original dentro de la zona segura.
        SafeArea(
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => Column(
                    children: [
                      EunoraAnalyticsSectionHeader(
                        title: 'Tu progreso',
                        subtitle: 'Una mirada amable a tu semana.',
                        selectedTab: 'Resumen',
                        keyPrefix: 'analytics_tab',
                        backKey: const ValueKey('analytics_back'),
                        backIconAsset: 'assets/icons/actions/back.png',
                        onBack: () => widget.onTabSelected(0),
                        onSelectTab: (tab) {
                          if (tab == 'Tiempos') {
                            _openTimes();
                          } else if (tab == 'Bienestar') {
                            _openWellbeing();
                          } else if (tab == 'Progreso') {
                            _openProgress();
                          } else {
                            _comingSoon(tab);
                          }
                        },
                      ),

                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('analytics_scroll'),
                          physics: const ClampingScrollPhysics(),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: _content(
                                compact: constraints.maxHeight < 760,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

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
