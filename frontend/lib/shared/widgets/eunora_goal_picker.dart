import 'package:flutter/material.dart';

import '../../core/theme/eunora_tokens.dart';
import '../../core/theme/eunora_typography.dart';
import '../../features/goals/domain/goals_data.dart';

/// Shared compact bottom sheet for choosing existing goals and focus items.
Future<String?> showEunoraGoalChoices({
  required BuildContext context,
  required String title,
  required String description,
  required List<Widget> options,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: Colors.white,
  builder: (sheetContext) => SafeArea(
    top: false,
    child: LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: constraints.maxHeight * .90,
          maxWidth: 440,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title, style: EunoraTypography.pageTitleStyle),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: const Icon(Icons.close, color: EunoraTokens.ink),
                  ),
                ],
              ),
              Text(description, style: EunoraTypography.secondaryStyle),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  key: const ValueKey('eunora_goal_choices_list'),
                  shrinkWrap: true,
                  primary: false,
                  physics: const ClampingScrollPhysics(),
                  children: [
                    for (final option in options) ...[
                      option,
                      const SizedBox(height: 4),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ),
);

/// null means dismissed; [noneValue] explicitly removes the relationship.
Future<String?> showEunoraGoalPicker({
  required BuildContext context,
  required List<EunoraGoal> goals,
  required String? selectedId,
  String noneValue = '',
  String keyPrefix = 'goal_picker',
  bool allowNone = true,
}) {
  final ordered = [...goals]
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return showEunoraGoalChoices(
    context: context,
    title: 'Elige un objetivo',
    description: allowNone
        ? 'Elige un objetivo de tu lista o continúa sin vincularlo.'
        : 'Elige un objetivo con tareas disponibles.',
    options: [
      if (allowNone)
        _GoalPickerOption(
          value: noneValue,
          optionKey: ValueKey('${keyPrefix}_none'),
          title: 'Sin objetivo',
          selected: selectedId == null,
          icon: Icons.remove,
        ),
      if (ordered.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            allowNone
                ? 'Aún no tienes objetivos. Puedes crearlos en Mis objetivos.'
                : 'No hay objetivos con tareas pendientes disponibles.',
            style: EunoraTypography.secondaryStyle,
          ),
        )
      else
        for (final goal in ordered)
          _GoalPickerOption(
            value: goal.id,
            optionKey: ValueKey('${keyPrefix}_${goal.id}'),
            title: goal.title,
            subtitle:
                '${_category(goal.category)}${goal.isCompleted ? ' · Completado' : ''}',
            selected: selectedId == goal.id,
          ),
    ],
  );
}

String _category(GoalCategory category) => switch (category) {
  GoalCategory.wellbeing => 'Bienestar',
  GoalCategory.study => 'Estudio',
  GoalCategory.personal => 'Personal',
  GoalCategory.work => 'Trabajo',
  GoalCategory.other => 'Otro',
};

class _GoalPickerOption extends StatelessWidget {
  const _GoalPickerOption({
    required this.value,
    required this.optionKey,
    required this.title,
    required this.selected,
    this.subtitle,
    this.icon,
  });
  final String value;
  final Key optionKey;
  final String title;
  final bool selected;
  final String? subtitle;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => EunoraGoalChoiceTile(
    key: optionKey,
    title: title,
    subtitle: subtitle,
    selected: selected,
    icon: icon,
    onTap: () => Navigator.pop(context, value),
  );
}

/// Golden counterpart of the personal-message selection card. Focus activities
/// may opt into the official teal palette without changing goal selectors.
class EunoraGoalChoiceTile extends StatelessWidget {
  const EunoraGoalChoiceTile({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.icon,
    this.asset,
    this.activityTone = false,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final String? asset;
  final bool activityTone;

  @override
  Widget build(BuildContext context) {
    final soft = activityTone ? EunoraTokens.teal100 : EunoraTokens.amber100;
    final pale = activityTone ? EunoraTokens.teal50 : EunoraTokens.amber50;
    final border = activityTone ? EunoraTokens.teal200 : EunoraTokens.amber200;
    final selectedBorder = activityTone
        ? EunoraTokens.teal500
        : EunoraTokens.amber500;
    final tone = activityTone ? EunoraTokens.teal600 : EunoraTokens.amber600;
    final textTone = activityTone
        ? EunoraTokens.teal700
        : EunoraTokens.amber700;
    return Material(
      color: selected ? soft : pale,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? selectedBorder : border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        selected: selected,
        button: true,
        child: ListTile(
          dense: true,
          isThreeLine: subtitle?.contains('\n') ?? false,
          titleAlignment: ListTileTitleAlignment.center,
          contentPadding: const EdgeInsetsDirectional.only(start: 10, end: 10),
          leading: CircleAvatar(
            radius: 18,
            backgroundColor: soft,
            child: icon != null && asset == null
                ? Icon(icon, color: tone, size: 22)
                : Image.asset(
                    asset ?? 'assets/icons/features/goal.png',
                    width: 23,
                    height: 23,
                    color: tone,
                    colorBlendMode: BlendMode.srcIn,
                  ),
          ),
          title: Text(
            title,
            style: EunoraTypography.bodyStyle.copyWith(
              color: EunoraTokens.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: subtitle == null
              ? null
              : Text(
                  subtitle!,
                  style: EunoraTypography.secondaryStyle.copyWith(
                    color: textTone,
                  ),
                ),
          trailing: Icon(
            selected ? Icons.check_circle : Icons.circle_outlined,
            color: tone,
            size: 22,
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}
