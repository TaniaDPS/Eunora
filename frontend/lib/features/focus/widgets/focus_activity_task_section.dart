import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';

/// Objetivo + tarea actual, con altura determinada por el título y el texto.
/// Mantiene el espacio del control «Ver más» sin posiciones independientes.
class FocusActivityTaskSection extends StatelessWidget {
  const FocusActivityTaskSection({
    super.key,
    required this.activityTitle,
    required this.currentTaskRow,
  });

  final String activityTitle;
  final Widget currentTaskRow;

  static const _ink = Color(0xFF102A31);
  static const _green = Color(0xFF176B66);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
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
        const SizedBox(height: 1),
        Tooltip(
          message: activityTitle,
          child: Text(
            activityTitle,
            // Cuando un padre antiguo todavía impone una altura fija,
            // limitamos a una línea; en el diseño adaptable admite cuatro.
            maxLines: constraints.hasBoundedHeight ? 1 : 4,
            overflow: TextOverflow.ellipsis,
            style: EunoraTypography.bodyStyle.copyWith(
              fontWeight: FontWeight.w600,

              color: _ink,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Tarea en progreso',
          style: EunoraTypography.captionStyle.copyWith(
            fontWeight: FontWeight.w500,
            color: _green,
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: currentTaskRow,
        ),
      ],
    ),
  );
}
