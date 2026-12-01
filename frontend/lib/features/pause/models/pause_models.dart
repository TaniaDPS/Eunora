import 'package:flutter/material.dart';

enum PauseKind {
  breathing,
  meditation,
  sensory,
  mentalDump,
  stretch,
  walk,
  emotion,
  situation,
  screenBreak,
  environment,
}

class PauseSpec {
  const PauseSpec({
    required this.kind,
    required this.title,
    required this.duration,
    required this.headline,
    required this.description,
    required this.color,
    required this.softColor,
    required this.iconAsset,
    required this.backgroundAsset,
  });

  int get durationSeconds => switch (kind) {
    PauseKind.breathing => 120,
    PauseKind.meditation ||
    PauseKind.screenBreak ||
    PauseKind.environment => 300,
    PauseKind.walk => 600,
    PauseKind.emotion => 60,
    _ => 180,
  };
  final PauseKind kind;
  final String title;
  final String duration;
  final String headline;
  final String description;
  final Color color;
  final Color softColor;
  final String iconAsset;
  final String backgroundAsset;
}
