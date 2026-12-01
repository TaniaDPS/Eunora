import 'package:flutter/material.dart';

enum AgendaActivityKind {
  wellbeing,
  study,
  personal,
  work,
  other;

  String get label => switch (this) {
    wellbeing => 'Bienestar',
    study => 'Estudio',
    personal => 'Personal',
    work => 'Trabajo',
    other => 'Otro',
  };
}

enum AgendaSource { activity, goalTask, unplannedTask, habit }

class AgendaItem {
  const AgendaItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.kind,
    this.time,
    this.completed = false,
    this.durationMinutes,
    this.goalId,
    this.scheduledDate,
    this.source = AgendaSource.activity,
    this.taskId,
    this.habitId,
    this.timeZone,
    this.startTimeValue,
    this.endTimeValue,
  });

  final String id;
  final String title;
  final String subtitle;
  final AgendaActivityKind kind;
  final TimeOfDay? time;
  final bool completed;
  final int? durationMinutes;
  final DateTime? scheduledDate;
  final AgendaSource source;
  final String? taskId;
  final String? habitId;
  final String? timeZone;
  final String? startTimeValue;
  final String? endTimeValue;

  /// Identificador del objetivo compartido con Analítica y Enfoque.
  final String? goalId;

  AgendaItem copyWith({
    String? title,
    String? subtitle,
    AgendaActivityKind? kind,
    TimeOfDay? time,
    bool? completed,
    int? durationMinutes,
    String? goalId,
    DateTime? scheduledDate,
    bool clearTime = false,
  }) => AgendaItem(
    id: id,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    kind: kind ?? this.kind,
    time: clearTime ? null : time ?? this.time,
    completed: completed ?? this.completed,
    durationMinutes: durationMinutes ?? this.durationMinutes,
    goalId: goalId ?? this.goalId,
    scheduledDate: scheduledDate ?? this.scheduledDate,
    source: source,
    taskId: taskId,
    habitId: habitId,
    timeZone: timeZone,
    startTimeValue: startTimeValue,
    endTimeValue: endTimeValue,
  );
}
