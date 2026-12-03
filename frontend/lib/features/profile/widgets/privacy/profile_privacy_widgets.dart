part of '../../profile.dart';

class _ControlRow extends StatelessWidget {
  const _ControlRow({
    required this.iconPath,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
    this.danger = false,
  });

  final String iconPath;
  final Color iconColor;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          height: 68,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: EunoraTokens.border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Image.asset(
                  iconPath,
                  width: 22,
                  height: 22,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      Icon(Icons.shield_outlined, size: 22, color: iconColor),
                ),
              ),

              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: EunoraTypography.bodyStyle.copyWith(
                        color: EunoraTokens.ink,

                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: EunoraTypography.captionStyle.copyWith(
                        color: EunoraTokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                actionLabel,
                style: EunoraTypography.captionStyle.copyWith(
                  color: danger
                      ? EunoraTokens.coral700
                      : EunoraTokens.brandPurple,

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

class _PermissionsCard extends StatelessWidget {
  const _PermissionsCard({
    required this.usagePermission,
    required this.notificationsPermission,
    required this.calendarPermission,
    required this.onUsageChanged,
    required this.onNotificationsChanged,
    required this.onCalendarChanged,
    this.apiMode = false,
    this.usageStatus,
    this.notificationsStatus,
  });

  final bool usagePermission;
  final bool notificationsPermission;
  final bool calendarPermission;
  final bool apiMode;
  final String? usageStatus;
  final String? notificationsStatus;

  final ValueChanged<bool>? onUsageChanged;
  final ValueChanged<bool>? onNotificationsChanged;
  final ValueChanged<bool>? onCalendarChanged;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: EunoraTokens.border),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          apiMode ? 'Permisos del teléfono' : 'Permisos del dispositivo',
          style: EunoraTypography.pageTitleStyle.copyWith(
            color: EunoraTokens.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Eunora solo los usa para las funciones que eliges.',
          style: EunoraTypography.secondaryStyle.copyWith(
            color: EunoraTokens.muted,
          ),
        ),
        const SizedBox(height: 14),
        _PermissionItem(
          title: 'Uso de apps',
          subtitle: apiMode
              ? 'Acceso al uso durante el enfoque; autorización de datos aparte'
              : 'Tiempo en pantalla y patrones',
          value: usagePermission,
          nativeStatus: usageStatus,
          onChanged: onUsageChanged,
        ),
        const Divider(height: 1, color: EunoraTokens.border),
        _PermissionItem(
          title: 'Notificaciones',
          subtitle: 'Pausas y recordatorios suaves',
          value: notificationsPermission,
          nativeStatus: notificationsStatus,
          onChanged: onNotificationsChanged,
        ),
        if (!apiMode) ...[
          const Divider(height: 1, color: EunoraTokens.border),
          _PermissionItem(
            title: 'Calendario',
            subtitle: 'Solo para ajustar tu día',
            value: calendarPermission,
            onChanged: onCalendarChanged,
          ),
        ],
      ],
    ),
  );
}

class _PermissionItem extends StatelessWidget {
  const _PermissionItem({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.nativeStatus,
  });

  final String title;
  final String subtitle;
  final bool value;
  final String? nativeStatus;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 72),
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: EunoraTypography.sectionTitleStyle.copyWith(
                  color: EunoraTokens.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: EunoraTypography.secondaryStyle.copyWith(
                  color: EunoraTokens.muted,
                ),
              ),
              if (nativeStatus != null)
                Text(
                  switch (nativeStatus) {
                    'granted' => 'Concedido',
                    'denied' => 'No concedido',
                    'unsupported' => 'No disponible',
                    'checking' => 'Comprobando…',
                    _ => 'No pudimos comprobarlo',
                  },
                  style: EunoraTypography.captionStyle.copyWith(
                    color: nativeStatus == 'granted'
                        ? EunoraTokens.brandTeal
                        : EunoraTokens.muted,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (nativeStatus == null ||
            nativeStatus == 'granted' ||
            nativeStatus == 'denied')
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: EunoraTokens.brandTeal,
            activeTrackColor: EunoraTokens.teal200,
            inactiveThumbColor: EunoraTokens.neutral500,
            inactiveTrackColor: EunoraTokens.neutral200,
          ),
      ],
    ),
  );
}
