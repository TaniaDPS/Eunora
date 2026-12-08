part of '../../profile.dart';

class EunoraProfileToggleRow extends StatelessWidget {
  const EunoraProfileToggleRow({
    super.key,
    required this.iconPath,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.onInfo,
    this.infoTooltip,
    this.grouped = false,
    this.compact = false,
  });

  final String iconPath;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onInfo;
  final String? infoTooltip;
  final bool grouped;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onChanged == null ? null : () => onChanged!(!value),
          borderRadius: BorderRadius.circular(16),
          child: Row(
            children: [
              if (onInfo == null)
                _AssetIcon(path: iconPath, background: EunoraTokens.purple50)
              else
                IconButton(
                  tooltip: infoTooltip ?? 'Más información sobre $title',
                  onPressed: onInfo,
                  style: IconButton.styleFrom(
                    backgroundColor: EunoraTokens.purple50,
                  ),
                  icon: Image.asset(
                    iconPath,
                    width: 22,
                    height: 22,
                    color: EunoraTokens.brandPurple,
                    colorBlendMode: BlendMode.srcIn,
                    fit: BoxFit.contain,
                  ),
                ),
              SizedBox(width: compact ? 6 : 12),
              Expanded(
                child: _CardText(
                  title: title,
                  subtitle: subtitle,
                  allowWrap: onInfo != null,
                ),
              ),
              Switch(
                value: value,
                onChanged: onChanged,
                activeThumbColor: EunoraTokens.brandPurple,
                activeTrackColor: EunoraTokens.brandPurpleSoft,
              ),
            ],
          ),
        ),
      ],
    );
    return grouped
        ? Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 2 : 4),
            child: content,
          )
        : EunoraProfileCard(child: content);
  }
}
