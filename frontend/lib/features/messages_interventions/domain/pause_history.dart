import '../../../core/api/api_client.dart' show Json;
import 'messages_interventions.dart';

/// One row per confirmed execution; a suggestion without an execution is
/// displayed separately. Several real executions of one suggestion stay distinct.
class PauseHistoryEntry {
  const PauseHistoryEntry({this.pause, this.suggestion})
    : assert(pause != null || suggestion != null);

  final Json? pause;
  final EunoraIntervention? suggestion;

  String get id => (pause?['id'] as String?) ?? suggestion!.id;
  bool get isPause => pause != null;
  bool get fromSuggestion =>
      suggestion != null || pause?['intervention_id'] != null;
  DateTime get occurredAt => pause == null
      ? suggestion!.occurredAt
      : DateTime.parse(pause!['started_at'] as String);
  String get origin => switch (suggestion?.strategyName) {
    'user_requested' => 'Sugerencia voluntaria',
    'defense_demo' => 'Demostración',
    String _ => 'Sugerencia automática',
    _ => fromSuggestion ? 'Desde una sugerencia' : 'Por mi cuenta',
  };

  /// The pause completion screen records the three choices as 5, 3 and 1.
  /// Older intermediate scores are not a current three-choice response.
  String get helpfulnessLabel {
    final result = pause?['result'];
    final value = result is Map ? result['perceived_helpfulness'] : null;
    return switch (value) {
      5 => 'Sí',
      3 => 'Más o menos',
      1 => 'No',
      2 || 4 => 'Valoración anterior',
      _ => 'Sin respuesta',
    };
  }

  String get status => isPause
      ? switch (pause!['status']) {
          'completed' => 'Completada',
          'abandoned' => 'No completada',
          'active' => 'En curso',
          _ => 'Estado no disponible',
        }
      : switch (suggestion!.status) {
          EunoraInterventionStatus.accepted => 'Aceptada, sin pausa registrada',
          EunoraInterventionStatus.completed => 'Realizada (registro anterior)',
          _ => suggestion!.status.label,
        };
}

class PauseHistory {
  PauseHistory(List<EunoraIntervention> suggestions, List<Json> executions)
    : suggestions = {for (final item in suggestions) item.id: item},
      executions = {for (final row in executions) row['id'] as String: row};

  final Map<String, EunoraIntervention> suggestions;
  final Map<String, Json> executions;

  List<PauseHistoryEntry> get entries {
    final linked = executions.values
        .map((row) => row['intervention_id'] as String?)
        .whereType<String>()
        .toSet();
    return [
      for (final row in executions.values)
        PauseHistoryEntry(
          pause: row,
          suggestion: suggestions[row['intervention_id']],
        ),
      for (final item in suggestions.values)
        if (!linked.contains(item.id)) PauseHistoryEntry(suggestion: item),
    ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
  }

  List<PauseHistoryEntry> filtered(int filter) => entries.where((entry) {
    return switch (filter) {
      1 => entry.isPause,
      2 => entry.fromSuggestion,
      _ => true,
    };
  }).toList();

  bool _thisWeek(DateTime value, DateTime now) {
    final local = value.toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final first = DateTime(
      today.year,
      today.month,
      today.day - today.weekday + 1,
    );
    final day = DateTime(local.year, local.month, local.day);
    return !day.isBefore(first) && !day.isAfter(today);
  }

  bool _automatic(EunoraIntervention item) =>
      item.strategyName != 'user_requested' &&
      item.strategyName != 'defense_demo';

  int suggested(DateTime now) => suggestions.values
      .where((item) => _automatic(item) && _thisWeek(item.occurredAt, now))
      .length;
  int accepted(DateTime now) => suggestions.values
      .where(
        (item) =>
            _automatic(item) &&
            item.status == EunoraInterventionStatus.accepted &&
            _thisWeek(item.respondedAt ?? item.occurredAt, now),
      )
      .length;
  int requested(DateTime now) => suggestions.values
      .where(
        (item) =>
            item.strategyName == 'user_requested' &&
            _thisWeek(item.occurredAt, now),
      )
      .length;
  int requestedAccepted(DateTime now) => suggestions.values
      .where(
        (item) =>
            item.strategyName == 'user_requested' &&
            item.status == EunoraInterventionStatus.accepted &&
            _thisWeek(item.respondedAt ?? item.occurredAt, now),
      )
      .length;
  int completed(DateTime now) => executions.values
      .where(
        (row) =>
            row['status'] == 'completed' &&
            row['ended_at'] is String &&
            _thisWeek(DateTime.parse(row['ended_at'] as String), now),
      )
      .length;
}
