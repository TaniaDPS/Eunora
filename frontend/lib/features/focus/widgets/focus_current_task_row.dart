import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';

/// Fila compartida de 02.3 y 02.4: el botón sigue al título, sin superponerse.
/// Una tarea extensa se acorta visualmente, pero puede leerse con una pulsación
/// prolongada (Tooltip), sin desplazar las acciones inferiores del diseño.
class FocusCurrentTaskRow extends StatelessWidget {
  const FocusCurrentTaskRow({
    super.key,
    required this.title,
    required this.expanded,
    required this.showToggle,
    required this.onToggle,
    required this.toggleKey,
  });

  final String title;
  final bool expanded;
  final bool showToggle;
  final VoidCallback onToggle;
  final Key toggleKey;

  static const _ink = Color(0xFF102A31);
  static const _green = Color(0xFF176B66);

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Flexible(
        fit: FlexFit.loose,
        child: Tooltip(
          message: title,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: EunoraTypography.bodyStyle.copyWith(
              fontWeight: FontWeight.w600,
              color: _ink,
            ),
          ),
        ),
      ),
      if (showToggle) ...[
        const SizedBox(width: 8),
        Semantics(
          label: expanded ? 'Ver menos tareas' : 'Ver más tareas',
          button: true,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: toggleKey,
              onTap: onToggle,
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 88,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 36),
                  child: Center(
                    child: Text(
                      expanded ? 'Ver menos ⌃' : 'Ver más ⌄',
                      textAlign: TextAlign.center,
                      style: EunoraTypography.captionStyle.copyWith(
                        fontWeight: FontWeight.w500,
                        color: _green,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ],
  );
}
