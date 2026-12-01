import 'focus_overview.dart';

/// Contrato preparado para ser implementado por un adaptador HTTP/FastAPI.
abstract class FocusRepository {
  Future<FocusOverview> loadOverview();
}
