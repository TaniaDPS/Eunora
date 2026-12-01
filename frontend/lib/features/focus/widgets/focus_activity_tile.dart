import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../../home/domain/home_dashboard.dart';
import '../../home/presentation/home_formatters.dart';
import '../presentation/focus_labels.dart';

/// Presentación compartida de las actividades existentes en ambos selectores.
class FocusActivityTile extends StatelessWidget {
  const FocusActivityTile({
    super.key,
    required this.activity,
    required this.activities,
    required this.selected,
    required this.onTap,
  });

  final AgendaActivity activity;
  final List<AgendaActivity> activities;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isTask = activity.taskId != null;
    final isGoal = !activity.isAgendaItem && activity.goalId != null && !isTask;
    final parent = isTask && activity.goalId != null
        ? activities
              .where(
                (candidate) =>
                    !candidate.isAgendaItem &&
                    candidate.taskId == null &&
                    candidate.goalId == activity.goalId,
              )
              .firstOrNull
        : null;
    return ListTile(
      contentPadding: EdgeInsetsDirectional.only(
        start: isTask ? 36 : 20,
        end: 20,
      ),
      tileColor: isGoal ? EunoraTokens.teal50 : null,
      leading: Icon(
        isTask
            ? Icons.subdirectory_arrow_right
            : isGoal
            ? Icons.flag_outlined
            : Icons.event_note_outlined,
        color: EunoraTokens.brandTeal,
      ),
      title: Text(
        activity.title,
        style: EunoraTypography.bodyStyle.copyWith(
          fontWeight: isGoal ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: Text(
        [
          if (isGoal) 'Objetivo',
          if (isTask) 'Tarea',
          if (parent != null) 'Objetivo: ${parent.title}',
          '${activity.hasFixedTime ? '${HomeFormatters.time(activity.startsAt)} · ' : ''}${FocusLabels.category(activity.category)}',
        ].join('\n'),
      ),
      trailing: selected
          ? const Icon(
              Icons.check_circle_outline,
              color: EunoraTokens.brandTeal,
            )
          : null,
      onTap: onTap,
    );
  }
}
