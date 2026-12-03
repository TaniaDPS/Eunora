part of '../../profile.dart';

class _MasterPreference extends StatelessWidget {
  const _MasterPreference({
    required this.iconPath,
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String iconPath;
  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => EunoraProfileCard(
    color: Colors.white,
    child: Row(
      children: [
        _AssetIcon(path: iconPath, background: EunoraTokens.purple50),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: EunoraTypography.bodyStyle.copyWith(
              color: EunoraTokens.ink,

              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          value ? 'Activadas' : 'Desactivadas',
          style: EunoraTypography.captionStyle.copyWith(
            color: EunoraTokens.brandPurple,

            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 4),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: EunoraTokens.brandPurple,
          activeTrackColor: EunoraTokens.brandPurpleSoft,
        ),
      ],
    ),
  );
}

class EunoraProfileToggleRow extends StatelessWidget {
  const EunoraProfileToggleRow({
    super.key,
    required this.iconPath,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.onInfo,
    this.grouped = false,
    this.compact = false,
  });

  final String iconPath;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onInfo;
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
                  tooltip: 'Información sobre $title',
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

class _ChoiceGroup extends StatelessWidget {
  const _ChoiceGroup({
    required this.options,
    required this.selected,
    required this.onSelected,
    this.multiSelect = false,
  });

  final List<String> options;
  final Object selected;
  final ValueChanged<String>? onSelected;
  final bool multiSelect;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    runAlignment: WrapAlignment.center,
    spacing: 8,
    runSpacing: 8,
    children: options.map((option) {
      final isSelected = multiSelect
          ? (selected as Set<String>).contains(option)
          : selected == option;

      return ChoiceChip(
        label: Text(option),
        selected: isSelected,
        onSelected: onSelected == null ? null : (_) => onSelected!(option),
        selectedColor: _choiceColor(option),
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(
          color: isSelected ? EunoraTokens.purple400 : EunoraTokens.border,
        ),
        labelStyle: EunoraTypography.captionStyle.copyWith(
          color: isSelected ? EunoraTokens.purple700 : EunoraTokens.ink,

          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
        ),
      );
    }).toList(),
  );
}

Color _choiceColor(String option) {
  switch (option) {
    case 'Calmarme':
      return EunoraTokens.purple200;
    case 'Despejarme':
      return EunoraTokens.teal200;
    case 'Moverme':
      return EunoraTokens.blue200;
    case 'Entenderme':
      return EunoraTokens.pink200;
    case 'Desconectarme':
      return EunoraTokens.coral100;
    default:
      return EunoraTokens.purple200;
  }
}
