import 'package:flutter/material.dart';

import '../../../shared/widgets/eunora_goal_picker.dart';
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
    final pendingTasks = isGoal
        ? activities
              .where(
                (candidate) =>
                    !candidate.isAgendaItem &&
                    candidate.taskId != null &&
                    candidate.goalId == activity.goalId,
              )
              .length
        : 0;
    final category = FocusLabels.category(activity.category);
    final schedule = activity.hasFixedTime
        ? '${HomeFormatters.time(activity.startsAt)} · $category'
        : category;
    return EunoraGoalChoiceTile(
      title: activity.title,
      subtitle: [
        if (isGoal)
          'Objetivo · $pendingTasks ${pendingTasks == 1 ? 'tarea pendiente' : 'tareas pendientes'}',
        if (isTask)
          parent == null ? 'Tarea' : 'Tarea · Objetivo: ${parent.title}',
        if (!isGoal && !isTask)
          activity.category == AgendaCategory.habits ? 'Hábito' : 'Actividad',
        schedule,
      ].join('\n'),
      selected: selected,
      activityTone: activity.isAgendaItem || activity.goalId == null,
      asset: isGoal
          ? 'assets/icons/features/goal.png'
          : isTask
          ? 'assets/icons/features/task.png'
          : activity.category == AgendaCategory.habits
          ? 'assets/icons/features/habit.png'
          : 'assets/icons/navigation/calendar.png',
      onTap: onTap,
    );
  }
}
