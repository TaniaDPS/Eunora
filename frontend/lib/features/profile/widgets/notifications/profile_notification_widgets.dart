part of '../../profile.dart';

class _SilentHoursRow extends StatelessWidget {
  const _SilentHoursRow({
    required this.iconPath,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.onEdit,
  });

  final String iconPath;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    constraints: const BoxConstraints(minHeight: 72),
    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: EunoraTokens.border),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        _AssetIcon(path: iconPath, background: EunoraTokens.purple50),
        const SizedBox(width: 12),
        Expanded(
          child: InkWell(
            onTap: onEdit,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'No molestar',
                    style: EunoraTypography.bodyStyle.copyWith(
                      color: EunoraTokens.blue700,

                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: EunoraTypography.secondaryStyle.copyWith(
                      color: EunoraTokens.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: Colors.white,
          activeTrackColor: EunoraTokens.brandTeal,
          inactiveThumbColor: Colors.white,
          inactiveTrackColor: EunoraTokens.neutral200,
        ),
      ],
    ),
  );
}
