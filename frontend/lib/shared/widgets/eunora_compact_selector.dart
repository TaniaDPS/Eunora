import 'package:flutter/material.dart';

import '../../core/theme/eunora_tokens.dart';
import '../../core/theme/eunora_typography.dart';
import '../../features/goals/domain/goals_data.dart';
import 'eunora_goal_picker.dart';

/// Compact selection card used both in forms and in their option sheets.
class EunoraCompactSelector extends StatelessWidget {
  const EunoraCompactSelector({
    super.key,
    required this.label,
    required this.icon,
    required this.background,
    required this.tone,
    required this.onTap,
    this.selected,
  });

  final String label;
  final Widget icon;
  final Color background;
  final Color tone;
  final VoidCallback? onTap;
  final bool? selected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    enabled: onTap != null,
    child: Material(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected == true ? tone : EunoraTokens.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                SizedBox(width: 24, height: 24, child: Center(child: icon)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: EunoraTypography.secondaryStyle.copyWith(
                      color: EunoraTokens.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Icon(
                  onTap == null
                      ? Icons.lock_outline
                      : selected == null
                      ? Icons.keyboard_arrow_down_rounded
                      : selected!
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: tone,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The same category palette is used for Goals and Agenda.
class EunoraCategorySelector extends StatelessWidget {
  const EunoraCategorySelector({
    super.key,
    required this.category,
    required this.onTap,
    this.selected,
  });

  final GoalCategory category;
  final VoidCallback? onTap;
  final bool? selected;

  static String label(GoalCategory category) => switch (category) {
    GoalCategory.wellbeing => 'Bienestar',
    GoalCategory.study => 'Estudio',
    GoalCategory.personal => 'Personal',
    GoalCategory.work => 'Trabajo',
    GoalCategory.other => 'Otro',
  };

  static Color background(GoalCategory category) => switch (category) {
    GoalCategory.wellbeing => EunoraTokens.purple100,
    GoalCategory.study => EunoraTokens.blue100,
    GoalCategory.personal => EunoraTokens.pink100,
    GoalCategory.work => EunoraTokens.teal100,
    GoalCategory.other => EunoraTokens.neutral100,
  };

  static Color tone(GoalCategory category) => switch (category) {
    GoalCategory.wellbeing => EunoraTokens.purple600,
    GoalCategory.study => EunoraTokens.blue600,
    GoalCategory.personal => EunoraTokens.pink600,
    GoalCategory.work => EunoraTokens.teal700,
    GoalCategory.other => EunoraTokens.neutral700,
  };

  @override
  Widget build(BuildContext context) {
    final asset = switch (category) {
      GoalCategory.wellbeing => 'assets/icons/decorative/leaves.png',
      GoalCategory.study => 'assets/icons/features/task.png',
      GoalCategory.personal => 'assets/icons/features/book.png',
      GoalCategory.work || GoalCategory.other => null,
    };
    final color = tone(category);
    return EunoraCompactSelector(
      label: label(category),
      icon: asset == null
          ? Icon(
              category == GoalCategory.work
                  ? Icons.work_outline
                  : Icons.flag_outlined,
              size: 20,
              color: color,
            )
          : Image.asset(asset, width: 20, height: 20, color: color),
      background: background(category),
      tone: color,
      selected: selected,
      onTap: onTap,
    );
  }
}

Future<GoalCategory?> showEunoraCategoryPicker({
  required BuildContext context,
  required GoalCategory selected,
  required String description,
  required String keyPrefix,
  String title = 'Elige un área',
}) async {
  final result = await showEunoraGoalChoices(
    context: context,
    title: title,
    description: description,
    options: [
      for (final category in GoalCategory.values)
        Builder(
          builder: (sheetContext) => EunoraCategorySelector(
            key: ValueKey('${keyPrefix}_${category.name}'),
            category: category,
            selected: selected == category,
            onTap: () => Navigator.pop(sheetContext, category.name),
          ),
        ),
    ],
  );
  return result == null ? null : GoalCategory.values.byName(result);
}
