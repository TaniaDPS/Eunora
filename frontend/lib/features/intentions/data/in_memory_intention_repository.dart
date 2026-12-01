import '../domain/intention_catalog.dart';
import '../domain/intention_repository.dart';

/// Solo la intención elegida se conserva mientras exista esta instancia.
/// Al reiniciar la aplicación, el estado DEMO vuelve a su valor inicial.
class InMemoryIntentionRepository implements IntentionRepository {
  InMemoryIntentionRepository([IntentionSelection? initialSelection]) {
    if (initialSelection != null) {
      _validate(initialSelection);
      _selection = initialSelection;
    }
  }

  IntentionSelection? _selection;

  @override
  Future<IntentionSelection?> loadSelection() async => _selection;

  @override
  Future<void> saveSelection(IntentionSelection selection) async {
    _validate(selection);
    _selection = selection;
  }

  static void _validate(IntentionSelection selection) {
    final area = findIntentionArea(selection.categoryId);
    if (area == null || !area.suggestions.contains(selection.title)) {
      throw ArgumentError('Selecciona una intención predeterminada válida.');
    }
  }
}
