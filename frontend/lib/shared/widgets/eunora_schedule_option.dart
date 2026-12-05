import 'package:flutter/material.dart';

import '../../core/theme/eunora_tokens.dart';
import '../../core/theme/eunora_typography.dart';

/// Shared schedule choice for activities and recurring habits.
class EunoraScheduleOption extends StatelessWidget {
  const EunoraScheduleOption({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.iconPath,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? iconPath;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? EunoraTokens.teal100 : Colors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: selected ? EunoraTokens.teal400 : EunoraTokens.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (iconPath != null) ...[
                Image.asset(
                  iconPath!,
                  width: 20,
                  height: 20,
                  fit: BoxFit.contain,
                ),
                const SizedBox(width: 6),
              ],

              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: EunoraTypography.secondaryStyle.copyWith(
                      color: selected ? EunoraTokens.teal700 : EunoraTokens.ink,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
