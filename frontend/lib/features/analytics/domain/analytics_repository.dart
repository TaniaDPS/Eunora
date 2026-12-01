import 'analytics_summary.dart';

/// Contrato de datos: sustituible por la integración real con FastAPI.
abstract class AnalyticsRepository {
  Future<AnalyticsSummary> loadSummary();
}
