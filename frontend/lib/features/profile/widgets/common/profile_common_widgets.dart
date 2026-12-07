part of '../../profile.dart';

String _settingsError(Object error) =>
    error is ApiException &&
        (error.status == 401 ||
            error.status == 403 ||
            error is SessionRecoveryException)
    ? 'No pudimos confirmar tu sesión. Vuelve a entrar para cambiar tus ajustes.'
    : 'No pudimos confirmar los cambios. Reintenta para consultar el estado guardado.';

class _SettingsFeedback extends StatelessWidget {
  const _SettingsFeedback({
    required this.busy,
    required this.error,
    required this.onRetry,
  });
  final bool busy;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (busy)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: LinearProgressIndicator(color: EunoraTokens.brandTeal),
        ),
      if (error != null) ...[
        Text(error!, style: EunoraTypography.secondaryStyle),
        TextButton(
          onPressed: busy ? null : onRetry,
          child: const Text('Reintentar'),
        ),
      ],
    ],
  );
}

class EunoraProfileInfoCard extends StatelessWidget {
  const EunoraProfileInfoCard({
    super.key,
    required this.iconPath,
    required this.text,
    this.title,
    this.color = Colors.white,
    this.borderColor = EunoraTokens.border,
    this.textAlign = TextAlign.start,
    this.iconBackground = Colors.white,
    this.spacious = false,
  });

  final String iconPath;
  final String text;
  final String? title;
  final Color color;
  final Color borderColor;
  final TextAlign textAlign;
  final Color iconBackground;
  final bool spacious;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(spacious ? 20 : 14),
    decoration: BoxDecoration(
      color: color,
      border: Border.all(color: borderColor),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: spacious
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        _AssetIcon(path: iconPath, background: iconBackground),
        SizedBox(width: spacious ? 14 : 10),
        Expanded(
          child: Column(
            crossAxisAlignment: textAlign == TextAlign.center
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              if (title != null)
                Text(
                  title!,
                  style: EunoraTypography.bodyStyle.copyWith(
                    color: EunoraTokens.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (title != null) SizedBox(height: spacious ? 8 : 4),
              Text(
                text,
                textAlign: textAlign,
                style:
                    (spacious
                            ? EunoraTypography.bodyStyle
                            : EunoraTypography.captionStyle)
                        .copyWith(color: EunoraTokens.textSecondary),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _AssetIcon extends StatelessWidget {
  const _AssetIcon({required this.path, required this.background});

  final String path;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 42,
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(color: background, shape: BoxShape.circle),
    child: Image.asset(
      path,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
    ),
  );
}

class _CardText extends StatelessWidget {
  const _CardText({
    required this.title,
    required this.subtitle,
    this.allowWrap = false,
  });

  final String title;
  final String subtitle;
  final bool allowWrap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: allowWrap ? null : 2,
        overflow: allowWrap ? TextOverflow.visible : TextOverflow.ellipsis,
        style: EunoraTypography.bodyStyle.copyWith(
          color: EunoraTokens.ink,

          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        subtitle,
        maxLines: allowWrap ? null : 2,
        overflow: allowWrap ? TextOverflow.visible : TextOverflow.ellipsis,
        style: EunoraTypography.captionStyle.copyWith(
          color: EunoraTokens.muted,
        ),
      ),
    ],
  );
}

class EunoraProfileCard extends StatelessWidget {
  const EunoraProfileCard({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.compact = false,
  });

  final Widget child;
  final Color color;
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: compact ? 0 : 8),
    child: Material(
      color: Colors.transparent,
      child: Ink(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 12,
          vertical: compact ? 3 : 9,
        ),
        decoration: BoxDecoration(
          color: color,
          border: Border.all(color: EunoraTokens.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      ),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: EunoraTypography.sectionTitleStyle.copyWith(color: EunoraTokens.ink),
  );
}

Future<void> _showMessage(BuildContext context, String title, String message) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );
}

Future<bool> _requestSimulatedPermission(
  BuildContext context, {
  required String title,
  required String text,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: EunoraTokens.purple50,
                  shape: BoxShape.circle,
                ),

                child: Image.asset(
                  _securityIcon,
                  width: 30,
                  height: 30,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.shield_outlined,
                    color: EunoraTokens.purple600,
                    size: 30,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: EunoraTypography.pageTitleStyle.copyWith(
                  color: EunoraTokens.blue700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                text,
                textAlign: TextAlign.center,
                style: EunoraTypography.bodyStyle.copyWith(
                  color: EunoraTokens.muted,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext, true),
                style: FilledButton.styleFrom(
                  backgroundColor: EunoraTokens.brandTeal,
                  minimumSize: const Size.fromHeight(46),
                ),
                child: const Text('Permitir'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(sheetContext, false),
                child: const Text('Ahora no'),
              ),
            ],
          ),
        ),
      ),
    ) ??
    false;
