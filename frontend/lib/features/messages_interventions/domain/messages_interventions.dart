import 'package:flutter/foundation.dart';

import 'context_support.dart';

enum EunoraMessageTrigger { home, intentionDrift, intervention }

enum EunoraInterventionStatus {
  pending,
  accepted,
  postponed,
  rejected,
  dismissed,
  intentionalUse,
  completed,
}

extension InterventionStatusLabel on EunoraInterventionStatus {
  String get label => switch (this) {
    EunoraInterventionStatus.pending => 'Pendiente',
    EunoraInterventionStatus.accepted => 'Aceptada',
    EunoraInterventionStatus.postponed => 'Pospuesta',
    EunoraInterventionStatus.dismissed => 'Descartada',
    EunoraInterventionStatus.rejected => 'Rechazada',
    EunoraInterventionStatus.intentionalUse => 'Uso intencional',
    EunoraInterventionStatus.completed => 'Realizada',
  };
}

class EunoraMessage {
  const EunoraMessage({
    required this.id,
    required this.text,
    required this.triggers,
    required this.active,
    this.intentionId,
    this.intentionTitle,
    this.goalId,
    this.goalTitle,
  });
  final String id, text;
  final Set<EunoraMessageTrigger> triggers;
  final bool active;
  final String? intentionId, intentionTitle, goalId, goalTitle;
  EunoraMessage copyWith({bool? active}) => EunoraMessage(
    id: id,
    text: text,
    triggers: triggers,
    active: active ?? this.active,
    intentionId: intentionId,
    intentionTitle: intentionTitle,
    goalId: goalId,
    goalTitle: goalTitle,
  );
}

class EunoraIntervention {
  const EunoraIntervention({
    required this.id,
    required this.title,
    required this.status,
    required this.occurredAt,
    required this.durationMinutes,
    required this.reason,
    required this.response,
    required this.result,
    required this.usedInformation,
    this.helped = false,
    this.postponedUntil,
    this.respondedAt,
    this.reasonCode,
    this.strategyName,
    this.strategyVersion,
    this.recommendedExerciseId,
    this.feedbackRating,
    this.falsePositive = false,
    this.history = const [],
  });
  final String id, title, reason, response, result;
  final EunoraInterventionStatus status;
  final DateTime occurredAt;
  final int durationMinutes;
  final List<String> usedInformation;
  final bool helped;
  final DateTime? postponedUntil, respondedAt;
  final String? reasonCode, strategyName, strategyVersion, feedbackRating;
  final String? recommendedExerciseId;
  final bool falsePositive;
  final List<InterventionReply> history;

  String get iconAsset {
    final name = title.trim().toLowerCase();

    if (name.contains('respiración') || name.contains('respiracion')) {
      return 'assets/icons/wellbeing/breathe.png';
    }

    if (name.contains('recordatorio') ||
        name.contains('intención') ||
        name.contains('intencion')) {
      return 'assets/icons/features/compass.png';
    }

    if (name.contains('pausa sin pantalla')) {
      return 'assets/icons/status/aware.png';
    }

    if (name.contains('emoción') || name.contains('emocion')) {
      return 'assets/icons/emotions/emotion.png';
    }

    return 'assets/icons/features/intervention.png';
  }

  bool canRespondAt(DateTime now) =>
      status == EunoraInterventionStatus.pending ||
      (status == EunoraInterventionStatus.postponed &&
          postponedUntil != null &&
          !now.isBefore(postponedUntil!));
  EunoraIntervention copyWith({
    EunoraInterventionStatus? status,
    DateTime? postponedUntil,
  }) => EunoraIntervention(
    id: id,
    title: title,
    status: status ?? this.status,
    occurredAt: occurredAt,
    durationMinutes: durationMinutes,
    reason: reason,
    response: response,
    result: result,
    usedInformation: usedInformation,
    helped: helped,
    postponedUntil: postponedUntil ?? this.postponedUntil,
    respondedAt: respondedAt,
    reasonCode: reasonCode,
    strategyName: strategyName,
    strategyVersion: strategyVersion,
    recommendedExerciseId: recommendedExerciseId,
    feedbackRating: feedbackRating,
    falsePositive: falsePositive,
    history: history,
  );
}

class InterventionReply {
  const InterventionReply(this.action, this.at, this.postponedUntil);
  final EunoraInterventionStatus action;
  final DateTime at;
  final DateTime? postponedUntil;
}

abstract class MessagesInterventionsRepository extends ChangeNotifier {
  ContextSupportRepository? get contextSupport => null;
  bool get usesServerInterventions => false;
  Future<List<EunoraMessage>> loadMessages();
  Future<void> saveMessage(EunoraMessage message);
  Future<void> deleteMessage(String messageId);
  Future<void> setMessageActive({
    required String messageId,
    required bool active,
  });
  Future<List<EunoraIntervention>> loadInterventions();
  Future<void> updateIntervention(EunoraIntervention intervention);
  Future<EunoraIntervention> loadIntervention(String id) async =>
      (await loadInterventions()).firstWhere((item) => item.id == id);
  Future<List<EunoraIntervention>> loadDeliverableInterventions() async => [];
  Future<EunoraIntervention?> loadDeliverableIntervention(String id) async =>
      null;
  Future<void> saveInterventionFeedback(
    String id,
    String rating,
    bool falsePositive,
  ) => Future.error(UnsupportedError('Feedback no disponible'));
  Future<bool> hasPendingInterventionAction(String id) async => false;
  Future<bool> canDiscardRejectedResponse(String id) async => false;
  Future<void> discardRejectedResponse(String id) =>
      Future.error(UnsupportedError('No hay una respuesta rechazada'));
  Future<void> retryInterventionAction(String id) =>
      Future.error(UnsupportedError('No hay una respuesta pendiente'));
}
