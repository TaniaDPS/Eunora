import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../data/mood_energy_store.dart';

/// Shared visual presentation for today's records and the full history.
class WellbeingEntryCard extends StatelessWidget {
  const WellbeingEntryCard({
    super.key,
    required this.entry,
    required this.dateLabel,
    this.showDelete = false,
    this.onDelete,
  });

  final MoodEnergyEntry entry;
  final String dateLabel;
  final bool showDelete;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final moodIcon = switch (entry.mood) {
      1 => 'bad',
      2 => 'tense',
      3 => 'neutral',
      4 => 'good',
      5 => 'happy',
      _ => null,
    };
    final energyIcon = switch (entry.energy) {
      1 => Icons.battery_1_bar,
      2 => Icons.battery_2_bar,
      3 => Icons.battery_3_bar,
      4 => Icons.battery_5_bar,
      5 => Icons.battery_full,
      _ => Icons.battery_unknown,
    };
    final mood = Row(
      children: [
        if (moodIcon != null) ...[
          Image.asset(
            'assets/icons/emotions/$moodIcon.png',
            width: 28,
            height: 28,
            color: EunoraTokens.pink600,
            colorBlendMode: BlendMode.srcIn,
          ),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: EunoraTokens.pink100,
              borderRadius: BorderRadius.circular(EunoraTokens.radiusPill),
            ),
            child: Text(
              MoodEnergyStore.moodLabel(entry.mood),
              textAlign: TextAlign.center,
              style: EunoraTypography.captionStyle.copyWith(
                color: EunoraTokens.pink700,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
    final energy = Row(
      children: [
        RotatedBox(
          quarterTurns: 1,
          child: Icon(energyIcon, color: EunoraTokens.teal700, size: 26),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            entry.energy >= 1 && entry.energy <= 5
                ? 'Energía ${entry.energy} de 5'
                : 'Energía sin registro',
            style: EunoraTypography.captionStyle.copyWith(
              color: EunoraTokens.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    return Container(
      decoration: BoxDecoration(
        color: EunoraTokens.purple50,
        borderRadius: BorderRadius.circular(EunoraTokens.radiusLg),
        border: Border.all(color: EunoraTokens.purple200),
      ),
      padding: const EdgeInsets.all(EunoraTokens.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dateLabel,
                  style: EunoraTypography.cardTitleStyle.copyWith(
                    color: EunoraTokens.ink,
                  ),
                ),
              ),
              if (showDelete)
                IconButton(
                  tooltip: 'Eliminar registro',
                  onPressed: onDelete,
                  icon: Image.asset(
                    'assets/icons/actions/trash.png',
                    width: 20,
                    height: 20,
                    color: EunoraTokens.coral700,
                    colorBlendMode: BlendMode.srcIn,
                  ),
                ),
            ],
          ),
          const SizedBox(height: EunoraTokens.space2),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 240 ||
                  MediaQuery.textScalerOf(context).scale(12) > 15) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    mood,
                    const Divider(height: 20, color: Colors.black12),
                    energy,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: mood),
                  const SizedBox(width: 8),
                  const SizedBox(
                    height: 32,
                    child: VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: Colors.black12,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: energy),
                ],
              );
            },
          ),
          if (entry.note?.trim().isNotEmpty == true) ...[
            const SizedBox(height: EunoraTokens.space2),
            Text(
              entry.note!,
              style: EunoraTypography.secondaryStyle.copyWith(
                color: EunoraTokens.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
