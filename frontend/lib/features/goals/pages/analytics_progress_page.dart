import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/api/api_pause_executions.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../domain/progress_data.dart';
import '../domain/goals_data.dart';
import '../../habits/domain/habit_repository.dart';
import '../../habits/pages/mis_habitos_page.dart';
import '../../home/domain/home_repository.dart';
import 'analytics_goals_page.dart';
import '../../wellbeing/pages/analytics_advice_page.dart';
import '../../messages_interventions/pages/analytics_messages_page.dart';
import '../../messages_interventions/pages/analytics_interventions_page.dart';
import '../../messages_interventions/domain/messages_interventions.dart';
import '../data/demo/demo_progress_repository.dart';
import '../data/goals_backed_progress_repository.dart';
import '../../analytics/widgets/analytics_section_header.dart';
import '../../../core/theme/eunora_tokens.dart';

part '../widgets/analytics_progress_page_widgets.dart';

/// Figma 03.6 · Estadísticas · Progreso y objetivos.
/// Los valores llegan del repositorio: esta vista no inventa datos.
class EunoraAnalyticsProgressPage extends StatefulWidget {
  const EunoraAnalyticsProgressPage({
    super.key,
    required this.repository,
    required this.onTabSelected,
    this.goalsRepository,
    this.homeRepository,
    this.habitRepository,
    this.messagesInterventionsRepository,
    this.onSelectSection,
    this.onBack,
    this.pauseExecutions,
  });

  final ProgressRepository repository;
  final GoalsRepository? goalsRepository;
  final HomeRepository? homeRepository;
  final HabitRepository? habitRepository;
  final MessagesInterventionsRepository? messagesInterventionsRepository;
  final ValueChanged<int> onTabSelected;
  final ValueChanged<String>? onSelectSection;
  final VoidCallback? onBack;
  final ApiPauseExecutions? pauseExecutions;

  @override
  State<EunoraAnalyticsProgressPage> createState() =>
      _EunoraAnalyticsProgressPageState();
}

class _EunoraAnalyticsProgressPageState
    extends State<EunoraAnalyticsProgressPage> {
  static const _ink = Color(0xFF102A31);
  static const _muted = Color(0xFF667980);
  static const _teal = Color(0xFF176B66);
  static const _border = Color(0xFFD7E4E0);

  ProgressOverview? _overview;
  bool _loading = true;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant EunoraAnalyticsProgressPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _load();
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final overview = await widget.repository.loadOverview();
      if (!mounted || request != _request) {
        return;
      }
      setState(() {
        _overview = overview;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) {
        return;
      }
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  TextStyle _style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = _ink,
    FontStyle fontStyle = FontStyle.normal,
  }) {
    final double fontSize;

    if (size >= 18) {
      fontSize = EunoraTokens.fontTitle;
    } else if (size >= 13) {
      fontSize = EunoraTokens.fontSection;
    } else if (size >= 11) {
      fontSize = EunoraTokens.fontBody;
    } else if (size >= 10) {
      fontSize = EunoraTokens.fontSecondary;
    } else {
      fontSize = EunoraTokens.fontCaption;
    }

    return EunoraTypography.bodyStyle.copyWith(
      fontSize: fontSize,
      fontWeight: weight,
      color: color,
      fontStyle: fontStyle,
      height: 1.30,
    );
  }

  void _openTab(String tab) {
    if (widget.onSelectSection != null) {
      widget.onSelectSection!(tab);
    } else if (tab == 'Resumen') {
      Navigator.of(context).maybePop();
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$tab: navegación no conectada.')));
    }
  }

  Future<void> _openGoals({String? initialGoalId}) async {
    final repository = widget.goalsRepository;
    if (repository == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsGoalsPage(
          repository: repository,
          homeRepository: widget.homeRepository,
          messagesRepository: widget.messagesInterventionsRepository,
          initialGoalId: initialGoalId,
          onTabSelected: (index) {
            Navigator.of(context).popUntil((route) => route.isFirst);
            widget.onTabSelected(index);
          },
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openHabits(ProgressOverview progress) async {
    final repository = widget.habitRepository;
    if (repository == null) {
      _openDetails(
        title: 'Mis hábitos',
        child: _emptyText(
          'Hábitos completados hoy: ${_fraction(progress.habitsCompletedToday, progress.habitsPlannedToday)}.',
        ),
      );
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (pageContext) => EunoraMisHabitosPage(
          repository: repository,
          goalsRepository: widget.goalsRepository,
          onTabSelected: (index) {
            Navigator.of(pageContext).popUntil((route) => route.isFirst);
            widget.onTabSelected(index);
          },
          onBack: () => Navigator.of(pageContext).pop(),
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openMessages() async {
    final repository = widget.messagesInterventionsRepository;
    final homeRepository = widget.homeRepository;
    final goalsRepository = widget.goalsRepository;

    if (repository == null ||
        homeRepository == null ||
        goalsRepository == null) {
      _showNavigationUnavailable('Mis mensajes');
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsMessagesPage(
          repository: repository,
          homeRepository: homeRepository,
          goalsRepository: goalsRepository,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openInterventions() async {
    final repository = widget.messagesInterventionsRepository;
    if (repository == null) {
      _showNavigationUnavailable('Intervenciones');
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsInterventionsPage(
          pauseExecutions: widget.pauseExecutions,
          repository: repository,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
    if (mounted) await _load();
  }

  void _showNavigationUnavailable(String destination) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('No se pudo abrir $destination: faltan dependencias.'),
        ),
      );
  }

  void _openDetails({required String title, required Widget child}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFFF7FAF9),
      builder: (_) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .65,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: _style(17, weight: FontWeight.w600)),
                const SizedBox(height: 12),
                Expanded(child: SingleChildScrollView(child: child)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFFF7FAF9);

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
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

          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55, 0.85, 1.0],
                    colors: [
                      bg.withValues(alpha: 0.10),
                      bg.withValues(alpha: 0.0),
                      bg.withValues(alpha: 0.85),
                      bg,
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      EunoraAnalyticsSectionHeader(
                        title: 'Progreso y objetivos',
                        subtitle: 'Tus objetivos, hábitos e intervenciones.',
                        selectedTab: 'Progreso',
                        keyPrefix: 'progress_tab',
                        backKey: const ValueKey('progress_back'),
                        backIconAsset: 'assets/icons/actions/back.png',
                        onBack:
                            widget.onBack ??
                            () => Navigator.of(context).maybePop(),
                        onSelectTab: _openTab,
                      ),

                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('progress_scroll'),
                          physics: const ClampingScrollPhysics(),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  0,
                                  14,
                                  18,
                                ),
                                child: _body(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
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
}
