import '../../home/domain/home_dashboard.dart';
import 'focus_preparation.dart';

/// Contrato independiente: reemplazable por HTTP/FastAPI más adelante.
abstract class FocusPreparationRepository {
  Future<FocusPreparation> load({AgendaActivity? activity});

  /// La persistencia real llegará al integrar el backend.
  Future<void> saveMessage({AgendaActivity? activity, required String message});
}
