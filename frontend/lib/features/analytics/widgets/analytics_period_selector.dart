import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';

/// El mismo selector segmentado de Bienestar para todos los períodos.
class AnalyticsPeriodSelector extends StatelessWidget {
  const AnalyticsPeriodSelector({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
    required this.keyPrefix,
    this.keySuffixes = const ['0', '1', '2', '3'],
    this.enabled = true,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final String keyPrefix;
  final List<String> keySuffixes;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    const labels = ['Hoy', 'Esta\nsemana', 'Este\nmes', 'Personalizar'];
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Row(
        children: [
          for (var index = 0; index < labels.length; index++)
            Expanded(
              child: Material(
                color: selectedIndex == index
                    ? const Color(0xFF317C78)
                    : const Color(0xFFBFEDDD),
                child: Semantics(
                  selected: selectedIndex == index,
                  button: true,
                  child: InkWell(
                    key: ValueKey('${keyPrefix}_${keySuffixes[index]}'),
                    onTap: enabled ? () => onSelect(index) : null,
                    child: SizedBox(
                      height: 46,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Text(
                            labels[index],
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: EunoraTypography.bodyStyle.copyWith(
                              fontSize: EunoraTokens.fontCaption,
                              fontWeight: FontWeight.w500,
                              height: 1.30,
                              color: selectedIndex == index
                                  ? Colors.white
                                  : const Color(0xFF176B66),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Compact, consistent date caption for the two analytics sections.
class AnalyticsPeriodCaption extends StatelessWidget {
  const AnalyticsPeriodCaption({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ExcludeSemantics(
          child: Image.asset(
            'assets/icons/navigation/calendar.png',
            width: 14,
            height: 14,
            color: EunoraTokens.teal700,
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: EunoraTypography.bodyStyle.copyWith(
              fontSize: EunoraTokens.fontCaption,
              fontWeight: FontWeight.w500,
              height: 1.3,
              color: EunoraTokens.teal700,
            ),
          ),
        ),
      ],
    ),
  );
}
