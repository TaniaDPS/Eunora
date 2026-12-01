part of '../../profile.dart';

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({
    required this.name,
    required this.hasAccount,
    required this.onTap,
  });

  final String name;
  final bool hasAccount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: EunoraTokens.purple50,
          border: Border.all(color: EunoraTokens.purple300),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: EunoraTokens.purple500,
              child: Text(
                name.isEmpty ? 'A' : name[0].toUpperCase(),
                style: EunoraTypography.sectionTitleStyle.copyWith(
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: EunoraTypography.sectionTitleStyle.copyWith(
                  color: EunoraTokens.ink,
                ),
              ),
            ),
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  hasAccount ? 'Con cuenta' : 'Sin cuenta',
                  key: const Key('profile-account-status'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: EunoraTypography.captionStyle.copyWith(
                    color: EunoraTokens.purple700,

                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _JourneyStats extends StatelessWidget {
  const _JourneyStats({this.report, this.apiMode = false});
  final AnalyticsReportData? report;
  final bool apiMode;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 74),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: EunoraTokens.teal50,
      border: Border.all(color: EunoraTokens.teal300),
      borderRadius: BorderRadius.circular(18),
    ),
    child: IntrinsicHeight(
      child: Row(
        children: [
          _Stat(
            value: apiMode
                ? report?.data['days_since_profile_creation']?.toString() ?? '—'
                : _ProfileDefaults.journeyDays,
            label: apiMode ? 'días desde el inicio' : 'días con Eunora',
          ),
          const VerticalDivider(
            width: 22,
            thickness: 1,
            indent: 2,
            endIndent: 2,
            color: EunoraTokens.teal300,
          ),
          _Stat(
            value: apiMode
                ? report?.period['focus_effective_seconds'] == null
                      ? '—'
                      : '${(report!.period['focus_effective_seconds'] as int) ~/ 60} min'
                : _ProfileDefaults.focusTotal,
            label: apiMode ? 'foco esta semana' : 'de foco total',
          ),
          const VerticalDivider(
            width: 22,
            thickness: 1,
            indent: 2,
            endIndent: 2,
            color: EunoraTokens.teal300,
          ),
          _Stat(
            value: apiMode
                ? report?.period['pauses_completed']?.toString() ?? '—'
                : _ProfileDefaults.reconnectionMoments,
            label: apiMode ? 'pausas esta semana' : 'momentos de reconexión',
          ),
        ],
      ),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          value,
          textAlign: TextAlign.center,
          style: EunoraTypography.sectionTitleStyle.copyWith(
            color: EunoraTokens.ink,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: EunoraTypography.bodyStyle.copyWith(color: EunoraTokens.muted),
        ),
      ],
    ),
  );
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.iconPath,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onTap,
  });

  final String iconPath;
  final String title;
  final String subtitle;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          height: 70,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: EunoraTokens.border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              _CompactAssetIcon(path: iconPath),
              const SizedBox(width: 12),

              // Título y subtítulo ocupan el espacio disponible.
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.left,
                      style: EunoraTypography.sectionTitleStyle.copyWith(
                        color: EunoraTokens.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.left,
                      style: EunoraTypography.captionStyle.copyWith(
                        color: EunoraTokens.muted,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 10),

              // Solo el estado queda alineado a la derecha.
              Text(
                value,
                maxLines: 1,
                textAlign: TextAlign.right,
                style: EunoraTypography.captionStyle.copyWith(
                  color: EunoraTokens.muted,

                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CompactAssetIcon extends StatelessWidget {
  const _CompactAssetIcon({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    padding: const EdgeInsets.all(7),
    decoration: BoxDecoration(
      color: EunoraTokens.blue50,
      shape: BoxShape.circle,
    ),
    child: Image.asset(
      path,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
    ),
  );
}
