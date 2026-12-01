import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../domain/focus_session_progress.dart';

/// Lista compartida por Enfoque (02.3) y Descanso (02.4).
/// Las tareas pendientes se muestran primero y las completadas conservan
/// el tachado. Cada fila crece según el texto y la escala de fuente de Android;
/// la lista se desplaza dentro del espacio asignado por la pantalla.
class FocusTaskList extends StatelessWidget {
  const FocusTaskList({
    super.key,
    required this.progress,
    this.onToggleStep,
    this.shrinkWrap = false,
  });

  final FocusSessionProgress progress;
  final ValueChanged<String>? onToggleStep;

  /// Cuando es true, la lista ocupa la altura de sus tareas y deja el
  /// desplazamiento a la pantalla que la contiene.
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final steps = progress.orderedSteps;
    return ListView.builder(
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap
          ? const NeverScrollableScrollPhysics()
          : const ClampingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      itemCount: steps.length,
      itemBuilder: (_, index) {
        final step = steps[index];
        final done = progress.isStepCompleted(step.id);
        return Semantics(
          container: true,
          excludeSemantics: true,
          label: onToggleStep == null
              ? '${done ? 'Completada' : 'Pendiente'}: ${step.title}'
              : done
              ? 'Marcar ${step.title} como pendiente'
              : 'Marcar ${step.title} como completada',
          checked: done,
          button: onToggleStep != null,
          child: InkWell(
            key: ValueKey('focus_task_row_${step.id}'),
            onTap: onToggleStep == null ? null : () => onToggleStep!(step.id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 32),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(
                      done
                          ? Icons.check_circle_outline
                          : Icons.radio_button_unchecked,
                      size: 14,
                      color: done
                          ? const Color(0xFF176B66)
                          : const Color(0xFF667980),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${index + 1}. ${step.title}',
                        key: ValueKey('focus_task_${step.id}'),
                        softWrap: true,
                        style: EunoraTypography.captionStyle.copyWith(
                          color: done
                              ? const Color(0xFF667980)
                              : const Color(0xFF102A31),
                          decoration: done ? TextDecoration.lineThrough : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
