part of '../pages/agenda_page.dart';

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.label,
    required this.number,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final String number;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: selected ? const Color(0xFF8A78C7) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: selected
            ? BorderSide.none
            : BorderSide(color: EunoraTokens.border),
      ),
      child: InkWell(
        key: ValueKey('agenda_day_$label'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: _agendaScreenWidth(context) < 340 ? 60 : 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: EunoraTypography.caption,
                  fontFamily: EunoraTypography.fontFamily,
                  color: selected ? Colors.white : EunoraTokens.muted,
                ),
              ),
              Text(
                number,
                style: TextStyle(
                  fontSize: EunoraTypography.sectionTitle,
                  fontFamily: EunoraTypography.fontFamily,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : _EunoraAgendaPageState._ink,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ViewTab extends StatelessWidget {
  const _ViewTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      key: ValueKey('agenda_tab_${selected ? 'selected_$label' : label}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF7D63C2) : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : _EunoraAgendaPageState._subtle,
            fontSize: EunoraTypography.cardTitle,
            fontFamily: EunoraTypography.fontFamily,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}
