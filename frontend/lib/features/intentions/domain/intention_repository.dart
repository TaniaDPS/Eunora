import '../../home/domain/home_dashboard.dart';

/// Una única intención predeterminada activa en la sesión DEMO.
class IntentionSelection {
  const IntentionSelection({
    required this.categoryId,
    required this.title,
    this.resourceId,
  });

  final String? resourceId;

  final String categoryId;
  final String? title;

  ActiveIntention toActiveIntention() => ActiveIntention(
    id: resourceId ?? 'intention:$categoryId',
    title: title,
    supportingMessage: title == null
        ? null
        : 'Tu intención te acompaña durante el día',
  );
}

abstract class IntentionRepository {
  Future<IntentionSelection?> loadSelection();
  Future<void> saveSelection(IntentionSelection selection);
}
