import '../../domain/analytics_repository.dart';
import '../../domain/analytics_summary.dart';

/// Valores exclusivamente de demostración: reproducen el ejemplo de Figma 03.1.
/// No son estadísticas obtenidas del teléfono, el backend ni una persona real.
class DemoAnalyticsRepository implements AnalyticsRepository {
  @override
  Future<AnalyticsSummary> loadSummary() async => const AnalyticsSummary(
    isDemo: true,
    goalsCompleted: 10,
    pausesCompleted: 1,
    interventionsResponded: 3,
    goalsThisWeek: 2,
    focusTotal: '6 h 30 min',
    focusThisWeek: '1 h 30 min esta semana',
    wellbeingStatus: 'En equilibrio',
    wellbeingDetail: 'Ánimo positivo · descanso regular',
    patterns: [
      AnalyticsPattern(
        id: 'best-focus-hours',
        title: 'Horario de mayor foco',
        description: 'Tu concentración es mayor entre las 09:00 y 11:00',
        iconAsset: 'assets/icons/decorative/star.png',
      ),
      AnalyticsPattern(
        id: 'rest',
        title: 'Descansas mejor cuando cierras las pantallas',
        description: '+20% de foco al día siguiente',
        iconAsset: 'assets/icons/decorative/moon.png',
      ),
      AnalyticsPattern(
        id: 'mood',
        title: 'Ánimo registrado',
        description:
            'Tu ánimo positivo apareció con mayor frecuencia los días '
            'que cumpliste tus objetivos',
        iconAsset: 'assets/icons/decorative/heart.png',
      ),
    ],
    usageChange: '-28%',
    usageKind: AnalyticsUsageKind.recreational,
    comparisonKind: AnalyticsComparisonKind.previousWeek,
    focusChange: '+40%',
    bestDay: 'Mié',
  );
}

/// Alternativa explícita para entornos sin analíticas: nunca muestra cifras demo.
class EmptyAnalyticsRepository implements AnalyticsRepository {
  @override
  Future<AnalyticsSummary> loadSummary() async => AnalyticsSummary.empty;
}
