import '../../../app/analytics_destinations.dart';

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../domain/analytics_report.dart';
import '../../../core/usage/usage_capture_controller.dart';
import '../widgets/real_analytics_panel.dart';
import '../widgets/analytics_period_selector.dart';
import '../widgets/analytics_capture_help.dart';

import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../widgets/analytics_section_header.dart';
import '../../wellbeing/pages/analytics_wellbeing_page.dart';
import '../../goals/pages/analytics_progress_page.dart';
import '../../goals/domain/progress_data.dart';
import '../../wellbeing/domain/wellbeing_data.dart';
import '../../../core/theme/eunora_tokens.dart';

part '../widgets/analytics_times_page_widgets.dart';

/// Figma 03.2 · Estadísticas · Tiempo y enfoque.
/// Datos de demostración aislados: no implica acceso al uso real del teléfono.
class EunoraAnalyticsTimesPage extends StatefulWidget {
  const EunoraAnalyticsTimesPage({
    super.key,
    required this.isDemo,
    required this.onTabSelected,
    this.onSelectSection,
    this.onBack,
    this.historyRepository,
    this.usageCapture,
    this.progressRepository,
    this.wellbeingRepository,
  });

  final ValueChanged<String>? onSelectSection;
  final VoidCallback? onBack;
  final AnalyticsHistoryRepository? historyRepository;
  final UsageCaptureController? usageCapture;
  final ProgressRepository? progressRepository;
  final WellbeingRepository? wellbeingRepository;
  final bool isDemo;
  final ValueChanged<int> onTabSelected;

  @override
  State<EunoraAnalyticsTimesPage> createState() =>
      _EunoraAnalyticsTimesPageState();
}

class _EunoraAnalyticsTimesPageState extends State<EunoraAnalyticsTimesPage> {
  static const _ink = Color(0xFF102A31);
  static const _secondary = Color(0xFF667980);
  static const _teal = Color(0xFF176B66);
  static const _border = Color(0xFFD7E4E0);
  static const _blue = Color(0xFF87B8FF);
  static const _focus = Color(0xFF55B9A6);

  final _reportKey = GlobalKey<RealAnalyticsPanelState>();

  int _period = 1; // Figma comienza en «Esta semana».
  bool _excludeProductive = true;

  TextStyle _style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = _ink,
  }) {
    final double fontSize;

    if (size >= 20) {
      fontSize = size;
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
      height: 1.30,
    );
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  void _selectPeriod(int period) {
    if (period == 3) {
      _notice('Seleccionar fechas: disponible más adelante.');
    } else {
      setState(() => _period = period);
    }
  }

  void _setExcludeProductive(bool value) =>
      setState(() => _excludeProductive = value);

  void _openProgress() {
    if (widget.onSelectSection != null) {
      widget.onSelectSection!('Progreso');
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsProgressPage(
          repository:
              widget.progressRepository ??
              AnalyticsDestinations.progress(widget.isDemo),
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
  }

  bool get _showWeeklyDemo => widget.isDemo && _period == 1;

  Future<void> _refreshTimes() async {
    await _reportKey.currentState?.refresh();
  }

  Widget _scrollContent() {
    final real = widget.historyRepository != null;
    final scroll = SingleChildScrollView(
      key: const ValueKey('times_scroll'),
      physics: real
          ? const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics())
          : const ClampingScrollPhysics(),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: _content(),
          ),
        ),
      ),
    );
    if (!real) return scroll;
    // Same pull-to-refresh pattern, colors and accessibility label as Perfil.
    return RefreshIndicator(
      key: const ValueKey('times_pull_to_refresh'),
      onRefresh: _refreshTimes,
      color: EunoraTokens.brandTeal,
      backgroundColor: EunoraTokens.surface,
      semanticsLabel: 'Actualizar',
      child: scroll,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF7FAF9),
    body: Stack(
      fit: StackFit.expand,
      children: [
        // Fondo extendido a toda la pantalla.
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

        // Degradado suave hacia el fondo claro.
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55, 0.85, 1.0],
                  colors: [
                    const Color(0xFFF7FAF9).withValues(alpha: 0.10),
                    const Color(0xFFF7FAF9).withValues(alpha: 0.0),
                    const Color(0xFFF7FAF9).withValues(alpha: 0.85),
                    const Color(0xFFF7FAF9),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Contenido de Tiempos.
        SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Column(
                  children: [
                    EunoraAnalyticsSectionHeader(
                      title: 'Tiempo y enfoque',
                      subtitle: 'Mira qué tiempo te ayuda a avanzar.',
                      selectedTab: 'Tiempos',
                      trailing: SizedBox(
                        width: 44,
                        height: 44,
                        child: IconButton(
                          key: const ValueKey('times_capture_help'),
                          tooltip: '¿Cómo se observan estos tiempos?',
                          onPressed: () => showAnalyticsCaptureHelp(
                            context,
                            widget.usageCapture,
                            isDemo:
                                widget.isDemo &&
                                widget.historyRepository == null,
                            canRefresh: widget.historyRepository != null,
                          ),
                          icon: const Icon(
                            Icons.help_outline_rounded,
                            color: _teal,
                          ),
                        ),
                      ),
                      keyPrefix: 'times_tab',
                      backKey: const ValueKey('times_back'),
                      backIconAsset: 'assets/icons/actions/back.png',
                      onBack:
                          widget.onBack ??
                          () => Navigator.of(context).maybePop(),
                      onSelectTab: (tab) {
                        if (tab == 'Resumen') {
                          if (widget.onSelectSection != null) {
                            widget.onSelectSection!(tab);
                          } else {
                            Navigator.of(context).maybePop();
                          }
                        } else if (tab == 'Bienestar') {
                          if (widget.onSelectSection != null) {
                            widget.onSelectSection!(tab);
                          } else {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => EunoraAnalyticsWellbeingPage(
                                  progressRepository:
                                      widget.progressRepository ??
                                      AnalyticsDestinations.progress(
                                        widget.isDemo,
                                      ),
                                  repository:
                                      widget.wellbeingRepository ??
                                      AnalyticsDestinations.wellbeing(
                                        widget.isDemo,
                                      ),
                                  onTabSelected: widget.onTabSelected,
                                  onSelectSection: (nextTab) {
                                    if (nextTab == 'Tiempos') {
                                      Navigator.of(context).pop();
                                    } else if (nextTab == 'Resumen') {
                                      Navigator.of(context)
                                          .popUntil((route) => route.isFirst);
                                    } else if (nextTab == 'Progreso') {
                                      Navigator.of(context).pop();
                                      _openProgress();
                                    } else {
                                      _notice('$nextTab: pantalla pendiente.');
                                    }
                                  },
                                ),
                              ),
                            );
                          }
                        } else if (tab == 'Progreso') {
                          _openProgress();
                        } else {
                          _notice('$tab: pantalla pendiente.');
                        }
                      },
                    ),

                    Expanded(child: _scrollContent()),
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
