part of '../pages/agenda_replan_page.dart';

class _ConflictCard extends StatelessWidget {
  const _ConflictCard({
    required this.color,
    required this.border,
    required this.iconPath,
    required this.title,
    required this.subtitle,
  });

  final Color color;
  final Color border;
  final String iconPath;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        CircleAvatar(
          backgroundColor: Colors.white,
          radius: 22,
          child: Image.asset(
            iconPath,
            width: 25,
            height: 25,
            fit: BoxFit.contain,
            color: EunoraTokens.coral600,
            errorBuilder: (_, _, _) => const Icon(
              Icons.event_note_outlined,
              color: EunoraTokens.coral600,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: EunoraTypography.cardTitleStyle.copyWith(
                  color: EunoraTokens.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: EunoraTypography.captionStyle.copyWith(
                  color: EunoraTokens.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ReplanOption extends StatelessWidget {
  const _ReplanOption({
    required this.selected,
    required this.iconPath,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final String iconPath;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: selected
            ? EunoraTokens.purple50
            : Colors.white.withValues(alpha: 0.85),
        border: Border.all(
          color: selected ? EunoraTokens.purple300 : EunoraTokens.border,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 23,
            backgroundColor: selected
                ? EunoraTokens.purple200
                : EunoraTokens.neutral200,
            child: Opacity(
              opacity: selected ? 1.0 : 0.40,
              child: Image.asset(
                iconPath,
                width: 25,
                height: 25,
                fit: BoxFit.contain,
                color: EunoraTokens.purple700,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.auto_awesome,
                  color: EunoraTokens.purple700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: EunoraTypography.cardTitleStyle.copyWith(
                    color: EunoraTokens.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: EunoraTypography.captionStyle.copyWith(
                    color: EunoraTokens.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            selected
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
            color: selected ? EunoraTokens.purple500 : EunoraTokens.neutral400,
          ),
        ],
      ),
    ),
  );
}
