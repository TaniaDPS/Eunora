import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../domain/wellbeing_data.dart';
import '../../analytics/domain/analytics_summary.dart';
import 'analytics_focus_pattern_page.dart';

/// Figma 03.4 · Patrones. Muestra todos los patrones detectados y permite
/// filtrarlos por Foco, Bienestar o Hábitos.
class EunoraAnalyticsPatternsPage extends StatefulWidget {
  const EunoraAnalyticsPatternsPage({
    super.key,
    required this.repository,
    required this.onTabSelected,
    this.summaryPatterns,
  });

  final WellbeingRepository repository;
  final List<AnalyticsPattern>? summaryPatterns;
  final ValueChanged<int> onTabSelected;

  @override
  State<EunoraAnalyticsPatternsPage> createState() =>
      _EunoraAnalyticsPatternsPageState();
}

class _EunoraAnalyticsPatternsPageState
    extends State<EunoraAnalyticsPatternsPage> {
  static const _ink = Color(0xFF102A31);
  static const _muted = Color(0xFF667980);
  static const _teal = Color(0xFF176B66);
  static const _border = Color(0xFFD7E4E0);

  List<WellbeingRecord> _records = const [];
  bool _loading = true;
  bool _failed = false;
  WellbeingPatternCategory? _selectedCategory;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });

    try {
      final records = await widget.repository.loadRecords();
      if (!mounted) return;
      setState(() {
        _records = records;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  List<WellbeingPattern> get _allPatterns {
    final summary = widget.summaryPatterns;
    final existing = WellbeingAnalysis(_records).patterns(_records);
    if (summary == null) return existing;
    return [
      for (final p in summary)
        WellbeingPattern(
          p.id,
          p.title,
          p.description,
          p.iconAsset,
          WellbeingPatternCategory.focus,
        ),
      for (final p in existing)
        if (!summary.any((item) => item.id == p.id)) p,
    ];
  }

  List<WellbeingPattern> get _visiblePatterns {
    final patterns = _allPatterns;
    final category = _selectedCategory;
    if (category == null) return patterns;
    return patterns.where((pattern) => pattern.category == category).toList();
  }

  TextStyle _style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = _ink,
  }) {
    final fontSize = switch (size) {
      >= 20 => size,
      >= 16 => 20.0,
      >= 14 => 16.0,
      >= 11 => 14.0,
      >= 10 => 13.0,
      _ => 12.0,
    };

    return EunoraTypography.bodyStyle.copyWith(
      fontSize: fontSize,
      fontWeight: weight,
      color: color,
      height: 1.3,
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
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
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
                      _header(),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('patterns_scroll'),
                          physics: const ClampingScrollPhysics(),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  0,
                                  20,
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

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            key: const ValueKey('patterns_back'),
            onPressed: () => Navigator.of(context).maybePop(),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),

            icon: Image.asset(
              'assets/icons/actions/back.png',
              width: 22,
              height: 22,
              fit: BoxFit.contain,
              color: _ink,
              colorBlendMode: BlendMode.srcIn,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.arrow_back, size: 22, color: _ink),
            ),
          ),
          const SizedBox(width: 17),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Patrones que te ayudan',
                  key: const ValueKey('patterns_page_title'),
                  style: _style(16, weight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  'Se construyen con tus registros y rutinas.',
                  style: _style(10, color: _muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _filters(),
        const SizedBox(height: 16),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(44),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_failed)
          Center(
            child: TextButton(
              onPressed: _load,
              child: const Text(
                'No se pudieron cargar los patrones. Reintentar',
              ),
            ),
          )
        else if (_visiblePatterns.isEmpty)
          Container(
            key: const ValueKey('patterns_empty'),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: _border),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              _allPatterns.isEmpty
                  ? 'Aún no hay registros suficientes para identificar patrones.'
                  : 'No hay patrones disponibles en esta categoría.',
              textAlign: TextAlign.center,
              style: _style(11, color: _muted),
            ),
          )
        else ...[
          for (final pattern in _visiblePatterns) ...[
            _patternCard(pattern),
            const SizedBox(height: 11),
          ],
          const SizedBox(height: 20),
          Text(
            'Toca un patrón para conocer el detalle.',
            textAlign: TextAlign.center,
            style: _style(10, color: _muted),
          ),
          const SizedBox(height: 18),
        ],
      ],
    );
  }

  Widget _filters() {
    const filters =
        <({String label, WellbeingPatternCategory? category, int flex})>[
          (label: 'Todos', category: null, flex: 70),
          (label: 'Foco', category: WellbeingPatternCategory.focus, flex: 70),
          (
            label: 'Bienestar',
            category: WellbeingPatternCategory.wellbeing,
            flex: 82,
          ),
          (
            label: 'Hábitos',
            category: WellbeingPatternCategory.habits,
            flex: 78,
          ),
        ];

    return Row(
      children: [
        for (var index = 0; index < filters.length; index++) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            flex: filters[index].flex,
            child: _filterButton(
              label: filters[index].label,
              category: filters[index].category,
              key: ValueKey(
                'patterns_filter_${filters[index].label.toLowerCase()}',
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _filterButton({
    required String label,
    required WellbeingPatternCategory? category,
    required Key key,
  }) {
    final selected = _selectedCategory == category;

    return Material(
      color: selected ? _teal : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => _selectedCategory = category),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? _teal : const Color(0xFFE4E9F0),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _style(
              10,
              weight: FontWeight.w500,
              color: selected ? Colors.white : const Color(0xFF5F708F),
            ),
          ),
        ),
      ),
    );
  }

  Widget _patternCard(WellbeingPattern pattern) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('patterns_card_${pattern.id}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          if (pattern.id == 'best-focus-hours') {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => EunoraAnalyticsFocusPatternPage(
                  records: _records,
                  pattern: pattern,
                  onTabSelected: (index) {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    widget.onTabSelected(index);
                  },
                ),
              ),
            );
          } else {
            _showPatternDetails(pattern);
          }
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 88),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _patternColor(pattern.id),
                  shape: BoxShape.circle,
                ),
                padding: const EdgeInsets.all(8),
                child: Image.asset(
                  pattern.iconAsset,
                  fit: BoxFit.contain,
                  color: Color(pattern.iconColorValue),
                  colorBlendMode: BlendMode.srcIn,
                  errorBuilder: (_, _, _) => Icon(
                    _patternFallback(pattern.id),
                    color: Color(pattern.iconColorValue),
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      pattern.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _style(10, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pattern.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _style(9, color: _muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right,
                color: Color(0xFF5F708F),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showPatternDetails(WellbeingPattern pattern) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(pattern.title, style: _style(16, weight: FontWeight.w600)),
                const SizedBox(height: 10),
                Text(pattern.description, style: _style(13, color: _muted)),
                const SizedBox(height: 16),
                Text(
                  'Esta observación se calcula a partir de los registros disponibles. Describe una asociación y no demuestra que una actividad cause directamente el resultado.',
                  style: _style(11, color: _muted),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Color _patternColor(String id) => switch (id) {
    'best-focus-hours' => const Color(0xFFFFEDCC),
    'rest' => const Color(0xFFE5F0FF),
    'meditation' => const Color(0xFFEEE5FF),
    _ => const Color(0xFFFFEAF2),
  };

  IconData _patternFallback(String id) => switch (id) {
    'best-focus-hours' => Icons.star_border,
    'rest' => Icons.nightlight_outlined,
    'meditation' => Icons.spa_outlined,
    _ => Icons.favorite_border,
  };
}
