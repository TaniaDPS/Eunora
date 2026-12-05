import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';

class AgendaBackground extends StatelessWidget {
  const AgendaBackground({
    super.key,
    required this.child,
    this.flipHorizontally = false,
  });

  final Widget child;
  final bool flipHorizontally;

  static const _background =
      'assets/images/backgrounds/04_botanical_background_schedule.png';

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFFF7FAF9);

    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: bg),

        Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: 0.20,
              child: Image.asset(
                _background,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (context, error, stackTrace) {
                  debugPrint('ERROR CARGANDO FONDO AGENDA: $error');
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),

        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55, 0.85, 1.0],
                  colors: [
                    bg.withValues(alpha: 0.10),
                    bg.withValues(alpha: 0.0),
                    bg.withValues(alpha: 0.85),
                    bg,
                  ],
                ),
              ),
            ),
          ),
        ),

        DefaultTextStyle.merge(
          style: const TextStyle(fontFamily: 'Inter'),
          child: child,
        ),
      ],
    );
  }
}

class AgendaHeader extends StatelessWidget {
  const AgendaHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 18, 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          key: const ValueKey('agenda_back'),
          onPressed: () => Navigator.maybePop(context),
          tooltip: 'Volver',
          icon: Image.asset(
            'assets/icons/actions/back.png',
            width: 24,
            height: 24,
            fit: BoxFit.contain,
            color: const Color(0xFF26385A),
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: EunoraTypography.pageTitleStyle.copyWith(
                    color: const Color(0xFF102A31),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: EunoraTypography.bodyStyle.copyWith(
                    color: EunoraTokens.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 12, right: 4),
            child: trailing!,
          ),
        ],
      ],
    ),
  );
}

class AgendaPrimaryButton extends StatelessWidget {
  const AgendaPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.color = const Color(0xFF8066C8),
  });

  final String label;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 48,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        shape: const StadiumBorder(),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

class AgendaChoiceChip extends StatelessWidget {
  const AgendaChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.selectedColor = EunoraTokens.blue100,
    this.alwaysColored = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color selectedColor;

  /// Las categorías mantienen su color incluso sin seleccionar.
  final bool alwaysColored;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    enabled: onTap != null,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(50),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: selected || alwaysColored ? selectedColor : Colors.white,
            borderRadius: BorderRadius.circular(50),
            border: Border.all(
              color: selected ? EunoraTokens.purple400 : EunoraTokens.border,
            ),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  const Icon(
                    Icons.check_rounded,
                    size: 13,
                    color: EunoraTokens.purple700,
                  ),
                  const SizedBox(width: 3),
                ],
                Text(
                  label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: EunoraTokens.ink,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
