import 'package:flutter/foundation.dart';

class ContextSupportData {
  const ContextSupportData({
    this.message,
    this.messageTrigger,
    required this.messageReason,
    this.focusMinutes,
    this.breakMinutes,
    required this.reason,
    required this.source,
    required this.sampleSize,
    required this.observedDays,
  });
  final String? message, messageTrigger;
  final String messageReason, reason, source;
  final int? focusMinutes, breakMinutes;
  final int sampleSize, observedDays;
}

abstract class ContextSupportRepository extends ChangeNotifier {
  Future<ContextSupportData> load({
    required String trigger,
    String? goalId,
    String? interventionId,
  });

  Future<ContextSupportData> loadHome() => load(trigger: 'start');

  void refresh() => notifyListeners();
}
