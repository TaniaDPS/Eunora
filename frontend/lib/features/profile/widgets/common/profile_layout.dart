part of '../../profile.dart';

class EunoraProfileSubpage extends StatelessWidget {
  const EunoraProfileSubpage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.onTabSelected,
    this.canPop = true,
    this.onRefresh,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final ValueChanged<int>? onTabSelected;
  final bool canPop;
  final Future<void> Function()? onRefresh;

  void _selectTab(BuildContext context, int index) {
    if (!canPop) return;
    if (index == 3) {
      Navigator.popUntil(context, (route) => route.isFirst);
    } else if (onTabSelected != null) {
      Navigator.popUntil(context, (route) => route.isFirst);
      onTabSelected!(index);
    }
  }

  @override
  Widget build(BuildContext context) => _ProfileShell(
    onTabSelected: (index) => _selectTab(context, index),
    onRefresh: onRefresh,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ProfileHeader(
          title: title,
          subtitle: subtitle,
          onBack: canPop ? () => Navigator.pop(context) : null,
        ),
        const SizedBox(height: 17),
        child,
      ],
    ),
  );
}

class _ProfileShell extends StatelessWidget {
  const _ProfileShell({
    required this.child,
    required this.onTabSelected,
    this.onRefresh,
  });

  final Widget child;
  final ValueChanged<int> onTabSelected;
  final Future<void> Function()? onRefresh;

  Widget _scrollContent() {
    final refresh = onRefresh;

    final scroll = SingleChildScrollView(
      physics: refresh == null
          ? const ClampingScrollPhysics()
          : const AlwaysScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: child,
    );

    if (refresh == null) return scroll;

    return RefreshIndicator(
      onRefresh: refresh,
      color: EunoraTokens.brandTeal,
      backgroundColor: EunoraTokens.surface,
      semanticsLabel: 'Actualizar',
      child: scroll,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: EunoraTokens.background,
    body: LayoutBuilder(
      builder: (context, constraints) {
        // En teléfonos usa todo el ancho.
        // En tablets evita que el contenido se estire demasiado.
        final contentWidth = constraints.maxWidth > 480
            ? 480.0
            : constraints.maxWidth;

        final navigation = EunoraBottomNav(
          selectedIndex: 3,
          onDestinationSelected: onTabSelected,
        );

        return Column(
          children: [
            Expanded(
              child: _ProfileBackground(
                child: SafeArea(
                  bottom: false,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: contentWidth,
                      height: onRefresh == null ? null : double.infinity,
                      child: _scrollContent(),
                    ),
                  ),
                ),
              ),
            ),
            ColoredBox(
              color: const Color(0xF9F7FAF9),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: navigation,
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.title,
    required this.subtitle,
    required this.onBack,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      IconButton(
        key: const Key('profile-back'),
        onPressed: onBack,
        padding: const EdgeInsets.only(top: 7),
        alignment: Alignment.topLeft,
        icon: Image.asset(_back, width: 22, height: 22, fit: BoxFit.contain),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 7),
            _PageHeading(title: title, subtitle: subtitle),
            if (trailing != null)
              Align(alignment: Alignment.centerRight, child: trailing!),
          ],
        ),
      ),
    ],
  );
}

class _ProfileBackground extends StatelessWidget {
  const _ProfileBackground({required this.child});

  final Widget child;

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

        child,
      ],
    );
  }
}

class _PageHeading extends StatelessWidget {
  const _PageHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: EunoraTypography.pageTitleStyle.copyWith(
          color: EunoraTokens.ink,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: EunoraTypography.bodyStyle.copyWith(color: EunoraTokens.muted),
      ),
    ],
  );
}
