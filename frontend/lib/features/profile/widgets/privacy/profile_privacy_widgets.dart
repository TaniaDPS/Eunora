part of '../../profile.dart';

class _PermissionsCard extends StatelessWidget {
  const _PermissionsCard({
    required this.usagePermission,
    required this.notificationsPermission,
    required this.onUsageChanged,
    required this.onNotificationsChanged,
    this.apiMode = false,
    this.usageStatus,
    this.notificationsStatus,
  });

  final bool usagePermission;
  final bool notificationsPermission;
  final bool apiMode;
  final String? usageStatus;
  final String? notificationsStatus;
  final ValueChanged<bool>? onUsageChanged;
  final ValueChanged<bool>? onNotificationsChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _SectionTitle('Permisos del teléfono'),
      const SizedBox(height: 8),
      _PermissionItem(
        title: 'Uso de apps',
        subtitle: 'Permite observar el uso de otras apps durante el día.',
        iconPath: _analyticIcon,
        background: const Color(0xFFF3F7FD),
        border: const Color(0xFFA9C8F2),
        iconColor: EunoraTokens.blue600,
        nativeStatus: apiMode ? usageStatus! : 'unsupported',
        onTap: onUsageChanged == null
            ? null
            : () => onUsageChanged!(!usagePermission),
      ),
      const SizedBox(height: 10),
      _PermissionItem(
        title: 'Notificaciones',
        subtitle: 'Recibe recordatorios y sugerencias suaves.',
        iconPath: _notificationIcon,
        background: const Color(0xFFFFF9F0),
        border: const Color(0xFFEBC879),
        iconColor: EunoraTokens.amber600,
        nativeStatus: apiMode ? notificationsStatus! : 'unsupported',
        onTap: onNotificationsChanged == null
            ? null
            : () => onNotificationsChanged!(!notificationsPermission),
      ),
    ],
  );
}

class _PermissionItem extends StatelessWidget {
  const _PermissionItem({
    required this.title,
    required this.subtitle,
    required this.iconPath,
    required this.background,
    required this.border,
    required this.iconColor,
    required this.nativeStatus,
    required this.onTap,
  });

  final String title, subtitle, iconPath, nativeStatus;
  final Color background, border, iconColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final granted = nativeStatus == 'granted';
    final available =
        nativeStatus != 'unsupported' && nativeStatus != 'checking';
    final label = switch (nativeStatus) {
      'granted' => 'Concedido',
      'denied' => 'No concedido',
      'unsupported' => 'No disponible',
      'checking' => 'Comprobando…',
      _ => 'No pudimos comprobarlo',
    };
    return Material(
      color: background,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: border),
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: available ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: Image.asset(iconPath, color: iconColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: EunoraTypography.bodyStyle.copyWith(
                        fontWeight: FontWeight.w700,
                        color: EunoraTokens.ink,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: EunoraTypography.secondaryStyle.copyWith(
                        color: EunoraTokens.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _StatusChip(active: granted, label: label),
                        if (available)
                          TextButton(
                            onPressed: onTap,
                            child: const Text('Configurar ›'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
