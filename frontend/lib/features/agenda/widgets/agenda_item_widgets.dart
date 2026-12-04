part of '../pages/agenda_page.dart';

class _AgendaItemCard extends StatelessWidget {
  const _AgendaItemCard({
    super.key,
    required this.item,
    required this.scheduled,
    required this.onToggle,
    required this.onEdit,
  });

  final AgendaItem item;
  final bool scheduled;
  final VoidCallback onToggle;
  final VoidCallback onEdit;

  static Color _categoryColor(AgendaActivityKind kind) => switch (kind) {
    AgendaActivityKind.personal => EunoraTokens.pink400,
    AgendaActivityKind.study => EunoraTokens.blue400,
    AgendaActivityKind.wellbeing => EunoraTokens.purple500,
    AgendaActivityKind.work => EunoraTokens.amber400,
    AgendaActivityKind.other => EunoraTokens.neutral500,
  };

  String _formattedTime(TimeOfDay? value) {
    if (value == null) return '';
    final hours = value.hour.toString().padLeft(2, '0');
    final minutes = value.minute.toString().padLeft(2, '0');
    return '$hours:$minutes';
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _agendaScreenWidth(context) < 340 ? 72 : 64,
    child: Row(
      children: [
        if (scheduled)
          SizedBox(
            width: 46,
            child: Text(
              _formattedTime(item.time),
              style: const TextStyle(
                color: _EunoraAgendaPageState._subtle,
                fontSize: EunoraTypography.caption,
                fontFamily: EunoraTypography.fontFamily,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: EunoraTokens.border),
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(10),
                bottomRight: Radius.circular(10),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              children: [
                Container(
                  key: ValueKey('agenda_category_${item.id}'),
                  width: 4,
                  height: _agendaScreenWidth(context) < 340 ? 72 : 64,
                  color: _categoryColor(item.kind),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF102A31),
                          fontSize: EunoraTypography.cardTitle,
                          fontFamily: EunoraTypography.fontFamily,
                          fontWeight: FontWeight.w600,
                          height: 1.18,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _EunoraAgendaPageState._subtle,
                          fontSize: EunoraTypography.caption,
                          fontFamily: EunoraTypography.fontFamily,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      _AgendaCategoryBadge(item: item),
                    ],
                  ),
                ),
                SizedBox(
                  width: 32,
                  child: IconButton(
                    key: ValueKey('agenda_toggle_${item.id}'),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 44,
                    ),
                    tooltip: item.completed
                        ? 'Marcar pendiente'
                        : 'Completar actividad',
                    onPressed: onToggle,
                    icon: Icon(
                      item.completed
                          ? Icons.check_circle_outline_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: EunoraTokens.teal700,
                      size: 21,
                    ),
                  ),
                ),
                if (scheduled)
                  SizedBox(
                    width: 32,
                    child: IconButton(
                      key: ValueKey('agenda_edit_${item.id}'),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 44,
                      ),
                      tooltip:
                          item.source == AgendaSource.habit ||
                              item.habitId != null
                          ? 'Editar hábito'
                          : 'Editar actividad',
                      onPressed: onEdit,
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 21,
                        color: EunoraTokens.muted,
                      ),
                    ),
                  )
                else
                  TextButton(
                    onPressed: onEdit,
                    style: TextButton.styleFrom(
                      foregroundColor: EunoraTokens.purple600,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(64, 40),
                    ),
                    child: const Text(
                      'Planificar',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                const SizedBox(width: 3),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// 05.2: tarjeta de actividades flexibles basada en el frame Figma 120:356.
/// Se diferencia de la tarjeta con horario porque presenta dos acciones
/// independientes y el icono identificador a la izquierda.
class _AgendaFlexibleCard extends StatelessWidget {
  const _AgendaFlexibleCard({
    super.key,
    required this.item,
    required this.onComplete,
    required this.onPlan,
    required this.onOpen,
  });

  final AgendaItem item;
  final VoidCallback onComplete;
  final VoidCallback onPlan;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final isHabit =
        item.source == AgendaSource.habit ||
        item.habitId != null ||
        item.subtitle.toLowerCase().startsWith('hábito');
    final accent = isHabit ? EunoraTokens.teal700 : EunoraTokens.pink600;
    final background = isHabit ? EunoraTokens.teal100 : EunoraTokens.pink100;
    final narrow = _agendaScreenWidth(context) < 340;
    return Container(
      key: ValueKey('agenda_flexible_${item.id}'),
      constraints: BoxConstraints(minHeight: narrow ? 90 : 82),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: EunoraTokens.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Tooltip(
            message: isHabit
                ? 'Editar hábito'
                : item.goalId != null
                ? 'Ver objetivo'
                : 'Editar actividad',
            child: InkWell(
              onTap: onOpen,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                key: ValueKey('agenda_flexible_icon_${item.id}'),
                width: narrow ? 39 : 44,
                height: narrow ? 39 : 44,
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,

                child: Image.asset(
                  isHabit
                      ? 'assets/icons/features/habit.png'
                      : 'assets/icons/features/task.png',
                  width: 28,
                  height: 28,
                  fit: BoxFit.contain,
                  color: accent,
                  colorBlendMode: BlendMode.srcIn,
                  errorBuilder: (_, _, _) => Icon(
                    isHabit
                        ? Icons.repeat_rounded
                        : Icons.assignment_turned_in_outlined,
                    color: accent,
                    size: 26,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF26385A),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.subtitle,
                  style: const TextStyle(
                    color: Color(0xFF7C879A),
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 3),
                _AgendaCategoryBadge(item: item),
              ],
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: narrow ? 82 : 92,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 28,
                  width: double.infinity,
                  child: TextButton(
                    key: ValueKey('agenda_plan_${item.id}'),
                    onPressed: onPlan,
                    style: TextButton.styleFrom(
                      backgroundColor: const Color(0xFFE7F0FC),
                      foregroundColor: const Color(0xFF2E446B),
                      padding: EdgeInsets.zero,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'Planificar',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 28,
                  width: double.infinity,
                  child: OutlinedButton(
                    key: ValueKey('agenda_complete_${item.id}'),
                    onPressed: onComplete,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF8A78C7),
                      side: const BorderSide(color: Color(0xFFD5C9F6)),
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      shape: const StadiumBorder(),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          item.completed
                              ? Icons.check_circle
                              : Icons.check_circle_outline,
                          size: 17,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            item.completed ? 'Deshacer' : 'Completar',
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AgendaCategoryBadge extends StatelessWidget {
  const _AgendaCategoryBadge({required this.item});
  final AgendaItem item;

  @override
  Widget build(BuildContext context) {
    final color = _AgendaItemCard._categoryColor(item.kind);
    return Container(
      key: ValueKey('agenda_category_badge_${item.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: .4)),
      ),
      child: Text(
        item.kind.label,
        style: EunoraTypography.captionStyle.copyWith(
          color: EunoraTokens.ink,
          fontSize: 9,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Aviso informativo debajo de las actividades sin horario (Figma 05.2).

class _AgendaFlexibleNotice extends StatelessWidget {
  const _AgendaFlexibleNotice();

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('agenda_flexible_notice'),
    width: double.infinity,
    height: 100,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: EunoraTokens.blue100,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/images/banners/no_schedule_banner.png',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) =>
              const ColoredBox(color: EunoraTokens.blue100),
        ),

        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'No todo necesita un horario',
                  textAlign: TextAlign.center,
                  style: EunoraTypography.cardTitleStyle.copyWith(
                    color: EunoraTokens.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Hazlo cuando tengas un momento',
                  textAlign: TextAlign.center,
                  style: EunoraTypography.secondaryStyle.copyWith(
                    color: EunoraTokens.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
