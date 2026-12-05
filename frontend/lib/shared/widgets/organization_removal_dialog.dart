import 'package:flutter/material.dart';

import '../../core/theme/eunora_tokens.dart';
import '../../core/theme/eunora_typography.dart';

/// Archiving preserves history; only personal messages are permanently deleted.
Future<bool> confirmOrganizationRemoval(
  BuildContext context, {
  required String title,
  required String name,
  required String explanation,
  bool permanent = false,
}) async {
  const color = EunoraTokens.coral600;
  const background = EunoraTokens.coral100;
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: EunoraTokens.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(EunoraTokens.radiusXl),
          ),
          scrollable: true,
          icon: CircleAvatar(
            radius: 28,
            backgroundColor: background,
            child: permanent
                ? Image.asset(
                    'assets/icons/actions/trash.png',
                    width: 28,
                    height: 28,
                    color: color,
                    colorBlendMode: BlendMode.srcIn,
                  )
                : Icon(Icons.archive_outlined, size: 28, color: color),
          ),
          title: Text(
            title,
            textAlign: TextAlign.center,
            style: EunoraTypography.pageTitleStyle.copyWith(
              color: permanent ? EunoraTokens.ink : EunoraTokens.coral700,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '«$name»',
                textAlign: TextAlign.center,
                style: EunoraTypography.bodyStyle.copyWith(
                  color: EunoraTokens.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                explanation,
                textAlign: TextAlign.center,
                style: EunoraTypography.bodyStyle.copyWith(
                  color: EunoraTokens.textSecondary,
                ),
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              style: OutlinedButton.styleFrom(
                foregroundColor: EunoraTokens.textSecondary,
                side: const BorderSide(color: EunoraTokens.border),
                shape: const StadiumBorder(),
              ),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
              ),
              child: Text(permanent ? 'Eliminar' : 'Archivar'),
            ),
          ],
        ),
      ) ==
      true;
}
