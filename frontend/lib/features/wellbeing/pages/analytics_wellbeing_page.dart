import '../../../app/analytics_destinations.dart';

import 'dart:math' as math;

import 'wellbeing_history_page.dart';
import 'registrar_animo_energia_page.dart';

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import 'analytics_patterns_page.dart';
import '../../goals/pages/analytics_progress_page.dart';
import '../../goals/domain/progress_data.dart';
import 'analytics_focus_pattern_page.dart';
import '../domain/wellbeing_data.dart';
import '../data/mood_energy_store.dart';
import '../widgets/wellbeing_entry_card.dart';
import '../../analytics/domain/analytics_calendar.dart';
import '../../analytics/widgets/analytics_section_header.dart';
import '../../analytics/widgets/analytics_period_selector.dart';
import '../../../core/theme/eunora_tokens.dart';

part '../widgets/analytics_wellbeing_page_widgets.dart';

/// Figma 03.3. El gráfico cambia según el período; los patrones se calculan
/// de forma independiente del selector Ánimo/Energía y muestran hasta cinco.
class EunoraAnalyticsWellbeingPage extends StatefulWidget {
  const EunoraAnalyticsWellbeingPage({
    super.key,
    required this.repository,
    required this.onTabSelected,
    this.onSelectSection,
    this.onBack,
    this.moodEnergyStore,
    this.progressRepository,
  });

  final WellbeingRepository repository;
  final ProgressRepository? progressRepository;
  final ValueChanged<int> onTabSelected;
  final ValueChanged<String>? onSelectSection;
  final VoidCallback? onBack;
  final MoodEnergyStore? moodEnergyStore;

  @override
  State<EunoraAnalyticsWellbeingPage> createState() => _WellbeingState();
}

class _WellbeingState extends State<EunoraAnalyticsWellbeingPage> {
  DateTime get _calendarNow =>
      widget.moodEnergyStore?.calendarNow ?? DateTime.now();
  DateTime _localTime(DateTime instant) =>
      widget.moodEnergyStore?.localTime(instant) ?? instant.toLocal();
  static const _ink = Color(0xFF102A31);
  static const _muted = Color(0xFF667980);
  static const _teal = Color(0xFF176B66);
  static const _border = Color(0xFFD7E4E0);

  List<WellbeingRecord> _all = const [];
  bool _loading = true;
  bool _failed = false;
  int _request = 0;
  WellbeingPeriod _period = WellbeingPeriod.week;
  WellbeingMetric _metric = WellbeingMetric.mood;
  DateTimeRange? _custom;

  @override
  void initState() {
    super.initState();
    widget.moodEnergyStore?.addListener(_onMoodEnergyChanged);
    _load();
  }

  @override
  void dispose() {
    widget.moodEnergyStore?.removeListener(_onMoodEnergyChanged);
    super.dispose();
  }

  void _onMoodEnergyChanged() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final records = await widget.repository.loadRecords();
      if (!mounted || request != _request) return;
      setState(() {
        _all = records;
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

  @override
  void didUpdateWidget(covariant EunoraAnalyticsWellbeingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.moodEnergyStore != widget.moodEnergyStore) {
      oldWidget.moodEnergyStore?.removeListener(_onMoodEnergyChanged);
      widget.moodEnergyStore?.addListener(_onMoodEnergyChanged);
    }
    if (oldWidget.repository != widget.repository ||
        oldWidget.moodEnergyStore != widget.moodEnergyStore) {
      _load();
    }
  }

  String get _periodCaption {
    final today = AnalyticsCalendar.date(_calendarNow);
    if (_period == WellbeingPeriod.custom && _custom != null) {
      return AnalyticsCalendar.periodLabel(
        'custom',
        _custom!.start,
        _custom!.end,
      );
    }
    final first = switch (_period) {
      WellbeingPeriod.week => AnalyticsCalendar.monday(today),
      WellbeingPeriod.month => AnalyticsCalendar.monthStart(today),
      _ => today,
    };
    return AnalyticsCalendar.periodLabel(_period.name, first, today);
  }

  List<WellbeingRecord> get _records {
    final now = _calendarNow;
    final today = DateTime(now.year, now.month, now.day);
    DateTime from;
    DateTime to = today;

    switch (_period) {
      case WellbeingPeriod.today:
        from = today;
      case WellbeingPeriod.week:
        from = DateTime(today.year, today.month, today.day - today.weekday + 1);
      case WellbeingPeriod.month:
        from = DateTime(today.year, today.month, 1);
      case WellbeingPeriod.custom:
        if (_custom == null) return const [];
        from = _custom!.start;
        to = _custom!.end;
    }

    return WellbeingAnalysis(_all).between(from, to);
  }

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

  void _openTab(String tab) {
    if (widget.onSelectSection != null) {
      widget.onSelectSection!(tab);
    } else if (tab == 'Resumen') {
      Navigator.of(context).maybePop();
    } else if (tab == 'Progreso') {
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => EunoraAnalyticsProgressPage(
            repository:
                widget.progressRepository ??
                AnalyticsDestinations.progressForWellbeing(widget.repository),
            onTabSelected: widget.onTabSelected,
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$tab: pantalla pendiente.')));
    }
  }

  Future<void> _openMoodEnergy() async {
    final store = widget.moodEnergyStore;
    if (store == null) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EunoraRegistrarAnimoEnergiaPage(
          store: store,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
  }

  void _openAllPatterns() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsPatternsPage(
          repository: widget.repository,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
  }

  Future<void> _choosePeriod(int index) async {
    if (index < 3) {
      setState(() => _period = WellbeingPeriod.values[index]);
      return;
    }

    final now = _calendarNow;
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _custom,
      helpText: 'Selecciona un período',
      saveText: 'Aplicar',
    );

    if (!mounted || selected == null) return;
    setState(() {
      _custom = selected;
      _period = WellbeingPeriod.custom;
    });
  }

  void _selectMetric(WellbeingMetric metric) =>
      setState(() => _metric = metric);

  Future<void> _refreshWellbeing() => _load();

  Widget _scrollContent() {
    final scroll = SingleChildScrollView(
      key: const ValueKey('wellbeing_scroll'),
      physics: const AlwaysScrollableScrollPhysics(
        parent: ClampingScrollPhysics(),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _body(),
          ),
        ),
      ),
    );

    return RefreshIndicator(
      key: const ValueKey('wellbeing_pull_to_refresh'),
      onRefresh: _refreshWellbeing,
      color: EunoraTokens.brandTeal,
      backgroundColor: EunoraTokens.surface,
      semanticsLabel: 'Actualizar',
      child: scroll,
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
          // Fondo oficial compartido por Analítica.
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

          // Degradado común.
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
                        title: 'Bienestar y patrones',
                        subtitle: 'Tu estado también forma parte del progreso.',
                        selectedTab: 'Bienestar',
                        keyPrefix: 'wellbeing_tab',
                        backKey: const ValueKey('wellbeing_back'),
                        backIconAsset: 'assets/icons/actions/back.png',
                        onBack:
                            widget.onBack ??
                            () => Navigator.of(context).maybePop(),
                        onSelectTab: _openTab,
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
}
