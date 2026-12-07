import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';

/// Objetivo + tarea actual, con altura determinada por el título y el texto.
/// Mantiene el espacio del control «Ver más» sin posiciones independientes.
class FocusActivityTaskSection extends StatelessWidget {
  const FocusActivityTaskSection({
    super.key,
    required this.activityTitle,
    required this.currentTaskRow,
    this.maxTitleLines,
  });

  final String activityTitle;
  final Widget currentTaskRow;

  /// Las sesiones activas fijan este límite sin depender de un LayoutBuilder,
  /// para permitir medir la altura real antes de asignar espacio al reloj.
  final int? maxTitleLines;

  static const _ink = Color(0xFF102A31);
  static const _green = Color(0xFF176B66);

  @override
  Widget build(BuildContext context) {
    final lines = maxTitleLines;
    if (lines != null) {
      return _content(lines);
    }
    return LayoutBuilder(
      builder: (context, constraints) => _content(
        constraints.hasBoundedHeight ? 1 : 4,
        compact: constraints.hasBoundedHeight && constraints.maxHeight <= 100,
      ),
    );
  }

  Widget _content(int lines, {bool compact = false}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Objetivo de esta sesión',
        style: EunoraTypography.captionStyle.copyWith(
          fontWeight: FontWeight.w500,
          color: _green,
        ),
      ),
      SizedBox(height: compact ? 0 : 5),
      Tooltip(
        message: activityTitle,
        child: Text(
          activityTitle,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
          style: EunoraTypography.bodyStyle.copyWith(
            fontWeight: FontWeight.w600,
            color: _ink,
          ),
        ),
      ),
      SizedBox(height: compact ? 2 : 14),
      Text(
        'Tarea en progreso',
        style: EunoraTypography.captionStyle.copyWith(
          fontWeight: FontWeight.w500,
          color: _green,
        ),
      ),
      SizedBox(height: compact ? 0 : 4),
      currentTaskRow,
    ],
  );
}
