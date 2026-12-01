import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Anillo de progreso utilizado en Enfoque (02.3) y Descanso (02.4).
class FocusRingPainter extends CustomPainter {
  const FocusRingPainter({required this.fraction});

  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    const thickness = 16.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - thickness) / 2;
    final track = Paint()
      ..color = const Color(0x33A1C6BE)
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness;
    final progress = Paint()
      ..color = const Color(0xB8A0C7C1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    // Mantiene el pequeño espacio superior original del frame.
    canvas.drawArc(
      rect,
      -math.pi / 2 + 0.10,
      (math.pi * 2 - 0.2) * fraction,
      false,
      progress,
    );
  }

  @override
  bool shouldRepaint(covariant FocusRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction;
}
