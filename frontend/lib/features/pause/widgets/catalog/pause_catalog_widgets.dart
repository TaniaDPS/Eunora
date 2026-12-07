part of '../../pages/pause_catalog_page.dart';

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.title,
    required this.color,
    required this.items,
    required this.onOpen,
  });

  final String title;
  final Color color;
  final List<PauseKind> items;
  final ValueChanged<PauseKind> onOpen;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .82),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: EunoraTypography.cardTitleStyle.copyWith(
            color: EunoraTokens.ink,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var index = 0; index < items.length; index++) ...[
              if (index > 0) const SizedBox(width: 10),
              Expanded(
                child: _PauseCard(
                  spec: pauseSpecs[items[index].index],
                  onTap: () => onOpen(items[index]),
                ),
              ),
            ],
          ],
        ),
      ],
    ),
  );
}

class _PauseCard extends StatelessWidget {
  const _PauseCard({required this.spec, required this.onTap});

  final PauseSpec spec;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(13),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: spec.softColor,
              child: Image.asset(
                spec.iconAsset,
                width: 18,
                height: 18,
                fit: BoxFit.contain,
                color: spec.color,
                colorBlendMode: BlendMode.srcIn,
                errorBuilder: (_, _, _) =>
                    Icon(Icons.circle, size: 12, color: spec.color),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    spec.kind == PauseKind.walk
                        ? 'Caminar con calma'
                        : spec.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: EunoraTypography.captionStyle.copyWith(
                      color: EunoraTokens.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '· ${spec.duration}',
                    style: EunoraTypography.captionStyle.copyWith(
                      color: EunoraTokens.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right,
              size: 18,
              color: EunoraTokens.muted,
            ),
          ],
        ),
      ),
    ),
  );
}
