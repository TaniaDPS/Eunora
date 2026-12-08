/// Datos presentados por la primera pantalla de Analítica (03.1).
/// Ninguna cifra se infiere ni inventa desde el widget.
class AnalyticsPattern {
  const AnalyticsPattern({
    required this.id,
    required this.title,
    required this.description,
    required this.iconAsset,
  });

  final String id;
  final String title;
  final String description;
  final String iconAsset;
}

enum AnalyticsUsageKind { recreational, observed }

enum AnalyticsComparisonKind { previousWeek, precedingEqualElapsedTime }

class AnalyticsSummary {
  const AnalyticsSummary({
    required this.isDemo,
    required this.goalsCompleted,
    required this.goalsThisWeek,
    required this.focusTotal,
    required this.focusThisWeek,
    required this.wellbeingStatus,
    required this.wellbeingDetail,
    required this.patterns,
    required this.usageChange,
    required this.usageKind,
    required this.comparisonKind,
    required this.focusChange,
    required this.bestDay,
    this.pausesCompleted,
    this.interventionsResponded,
    this.requestedInterventionsResponded,
  });

  final bool isDemo;
  final int? pausesCompleted;
  final int? interventionsResponded;

  /// Null for older servers that do not distinguish the origin.
  final int? requestedInterventionsResponded;

  /// Total de respuestas terminales, sin distinguir si la intervención fue
  /// automática o solicitada voluntariamente.
  ///
  /// Los campos de origen se conservan por separado para las pantallas que
  /// necesitan mostrar ese detalle, pero el resumen presenta una sola cifra.
  int? get totalInterventionsResponded {
    if (interventionsResponded == null &&
        requestedInterventionsResponded == null) {
      return null;
    }
    return (interventionsResponded ?? 0) +
        (requestedInterventionsResponded ?? 0);
  }

  final int? goalsCompleted;
  final int? goalsThisWeek;
  final String? focusTotal;
  final String? focusThisWeek;
  final String? wellbeingStatus;
  final String? wellbeingDetail;
  final List<AnalyticsPattern> patterns;
  final String? usageChange;
  final AnalyticsUsageKind usageKind;
  final AnalyticsComparisonKind comparisonKind;
  final String? focusChange;
  final String? bestDay;

  bool get hasData =>
      pausesCompleted != null ||
      interventionsResponded != null ||
      requestedInterventionsResponded != null ||
      goalsCompleted != null ||
      focusTotal != null ||
      wellbeingStatus != null ||
      patterns.isNotEmpty ||
      usageChange != null ||
      focusChange != null ||
      bestDay != null;

  static const empty = AnalyticsSummary(
    isDemo: false,
    goalsCompleted: null,
    goalsThisWeek: null,
    focusTotal: null,
    focusThisWeek: null,
    wellbeingStatus: null,
    wellbeingDetail: null,
    patterns: [],
    usageChange: null,
    usageKind: AnalyticsUsageKind.observed,
    comparisonKind: AnalyticsComparisonKind.precedingEqualElapsedTime,
    focusChange: null,
    bestDay: null,
  );
}
