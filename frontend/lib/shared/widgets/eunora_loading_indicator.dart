import 'package:flutter/material.dart';

import '../../core/theme/eunora_tokens.dart';
import '../../core/theme/eunora_typography.dart';

/// Indicador reutilizable para consultas cuyo resultado aún no está disponible.
class EunoraLoadingIndicator extends StatelessWidget {
  const EunoraLoadingIndicator({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox.square(
          dimension: 26,
          child: CircularProgressIndicator(
            color: EunoraTokens.teal700,
            strokeWidth: 2.5,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          textAlign: TextAlign.center,
          style: EunoraTypography.secondaryStyle,
        ),
      ],
    ),
  );
}
