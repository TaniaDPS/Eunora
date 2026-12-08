import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/api/api_client.dart';
import '../../domain/messages_interventions.dart';

/// Isolated, locally persisted demonstration. Never writes to the API or ML.
class DefenseInterventionsRepository extends MessagesInterventionsRepository {
  DefenseInterventionsRepository(this.owner);
  final String owner;
  String get _key => 'eunora.defense.intervention.$owner';
  static const messages = <String, String>{
    "eunora.social_media.mindful_use.v1": "¿Te gustaría hacer una pausa y elegir con calma cómo seguir usando las redes?",
    "eunora.social_media.care_for_time.v1": "Regálate una pausa sin pantalla y cuida el tiempo que quieres dedicar al teléfono.",
    "eunora.social_media.disconnect_to_rest.v1":
        "¿Qué tal una pausa sin pantalla para darte espacio para descansar?",
    "eunora.focus_study.one_thing.v1":
        "Una pausa breve puede ayudarte a volver a una sola tarea. ¿Te animas?",
    "eunora.focus_study.calm_attention.v1":
        "¿Te serviría una pausa para respirar y retomar el estudio con calma?",
    "eunora.focus_study.respect_focus_time.v1": "Tómate una pausa breve si la necesitas y vuelve a tu tiempo de concentración.",
    "eunora.rest.make_space.v1": "Regálate una pausa sin pantalla. Tu tiempo de descanso también importa.",
    "eunora.rest.recover_energy.v1":
        "¿Qué tal una pausa sin pantalla para recuperar energía a tu ritmo?",
    "eunora.rest.without_pressure.v1": "Puedes hacer una pausa sin exigirte nada más. Descansar también está bien.",
    "eunora.organization_goals.without_pressure.v1":
        "Haz una pausa para organizar tu día con calma, sin exigirte de más.",
    "eunora.organization_goals.step_by_step.v1": "Una pausa breve puede ayudarte a elegir el siguiente paso hacia tus objetivos.",
    "eunora.organization_goals.priorities.v1": "¿Te gustaría hacer una pausa y volver a lo que realmente importa para ti?",
    "eunora.emotional_wellbeing.listen_to_feelings.v1": "Haz una pausa si quieres y date un momento para escuchar cómo te sientes.",
    "eunora.emotional_wellbeing.patience.v1":
        "¿Te serviría una pausa para respirar y tratarte con paciencia?",
    "eunora.emotional_wellbeing.without_comparison.v1":
        "Date una pausa a tu ritmo, sin compararte con nadie.",
  };

  @override
  bool get usesServerInterventions => true; // Reuse the full response UI.

  Future<Map<String, dynamic>?> _read() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_key);
    return value == null
        ? null
        : (jsonDecode(value) as Map).cast<String, dynamic>();
  }

  Future<void> _write(Map<String, dynamic> row) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_key, jsonEncode(row))) {
      throw StateError('No se pudo guardar la demostración');
    }
    notifyListeners();
  }

  Future<EunoraIntervention> create(String preset) async {
    if (!messages.containsKey(preset)) throw ArgumentError.value(preset);
    final row = <String, dynamic>{
      'id': newClientId(),
      'preset': preset,
      'generated': DateTime.now().toIso8601String(),
      'status': 'pending',
    };
    await _write(row);
    return _decode(row);
  }

  EunoraIntervention _decode(Map<String, dynamic> row) {
    final preset = row['preset'] as String;
    final status = EunoraInterventionStatus.values.byName(
      row['status'] as String,
    );
    return EunoraIntervention(
      id: row['id'] as String,
      title: messages[preset]!,
      status: status,
      occurredAt: DateTime.parse(row['generated'] as String),
      durationMinutes: 0,
      reason: 'Solicitaste una demostración para la intención que elegiste.',
      response: status.label,
      result: 'Demostración guardada en este teléfono.',
      usedInformation: const [
        'La intención que elegiste para la demostración.',
      ],
      strategyName: 'defense_demo',
      recommendedExerciseId:
          preset.startsWith('eunora.social_media.') ||
              preset.startsWith('eunora.rest.')
          ? 'screenBreak'
          : 'breathing',
      postponedUntil: DateTime.tryParse(row['postponed'] as String? ?? ''),
      feedbackRating: row['rating'] as String?,
      falsePositive: row['rating'] == 'incorrect',
    );
  }

  @override
  Future<List<EunoraIntervention>> loadInterventions() async {
    final row = await _read();
    return row == null ? [] : [_decode(row)];
  }

  @override
  Future<void> updateIntervention(EunoraIntervention intervention) async {
    final row = await _read();
    if (row == null ||
        row['id'] != intervention.id ||
        !_decode(row).canRespondAt(DateTime.now())) {
      throw StateError('Sugerencia no disponible');
    }
    row['status'] = intervention.status.name;
    row['postponed'] = intervention.postponedUntil?.toIso8601String();
    await _write(row);
  }

  @override
  Future<void> saveInterventionFeedback(
    String id,
    String rating,
    bool falsePositive,
  ) async {
    final row = await _read();
    if (row == null || row['id'] != id) {
      throw StateError('Sugerencia no disponible');
    }
    row['rating'] = rating;
    await _write(row);
  }

  @override
  Future<List<EunoraMessage>> loadMessages() async => [];
  @override
  Future<void> saveMessage(EunoraMessage message) async =>
      throw UnsupportedError('Demo');
  @override
  Future<void> deleteMessage(String messageId) async =>
      throw UnsupportedError('Demo');
  @override
  Future<void> setMessageActive({
    required String messageId,
    required bool active,
  }) async => throw UnsupportedError('Demo');
}
