part of '../../pages/pause_activity_page.dart';

class _HeroVisual extends StatelessWidget {
  const _HeroVisual({required this.spec, required this.breathingAnimation});

  final PauseSpec spec;
  final Animation<double> breathingAnimation;

  @override
  Widget build(BuildContext context) {
    final breathing = spec.kind == PauseKind.breathing;
    final visual = AnimatedBuilder(
      animation: breathingAnimation,
      builder: (context, child) => Transform.scale(
        scale: breathing ? .82 + (breathingAnimation.value * .22) : 1,
        child: child,
      ),
      child: Container(
        width: 252,
        height: 252,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: spec.softColor.withValues(alpha: .88),
          boxShadow: [
            BoxShadow(
              color: spec.color.withValues(alpha: .20),
              blurRadius: 32,
              spreadRadius: 14,
            ),
          ],
        ),
        child: Center(
          child: breathing
              ? Image.asset(
                  'assets/images/ilustration/breathe.png',
                  width: 260,
                  height: 260,
                  fit: BoxFit.contain,
                )
              : Container(
                  width: 112,
                  height: 112,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                  ),

                  child: Center(
                    child: Image.asset(
                      spec.iconAsset,
                      width: 58,
                      height: 58,
                      fit: BoxFit.contain,
                      color: spec.color,
                      colorBlendMode: BlendMode.srcIn,
                      errorBuilder: (_, _, _) =>
                          Icon(Icons.spa_outlined, size: 58, color: spec.color),
                    ),
                  ),
                ),
        ),
      ),
    );

    return SizedBox(width: 300, height: 300, child: Center(child: visual));
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.color,
    required this.onPressed,
    this.enabled = true,
  });

  final String label;
  final Color color;
  final VoidCallback onPressed;
  final bool enabled;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 50,
    child: FilledButton(
      onPressed: enabled ? onPressed : null,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        disabledBackgroundColor: color.withValues(alpha: .28),
        shape: const StadiumBorder(),
      ),
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    ),
  );
}

class _ChecklistCard extends StatelessWidget {
  const _ChecklistCard({
    required this.items,
    required this.checked,
    required this.color,
    required this.softColor,
    required this.onChanged,
  });

  final List<String> items;
  final Set<int> checked;
  final Color color;
  final Color softColor;
  final void Function(int index, bool value) onChanged;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .86),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: color.withValues(alpha: .3)),
    ),
    child: Column(
      children: [
        for (var i = 0; i < items.length; i++)
          CheckboxListTile(
            value: checked.contains(i),
            onChanged: (value) => onChanged(i, value ?? false),
            activeColor: color,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(items[i], style: TextStyle(color: color, fontSize: 12)),
            secondary: CircleAvatar(
              radius: 14,
              backgroundColor: softColor,
              child: Text(
                '${i + 1}',
                style: TextStyle(color: color, fontSize: 11),
              ),
            ),
          ),
      ],
    ),
  );
}

class _SelectableTile extends StatelessWidget {
  const _SelectableTile({
    required this.label,
    required this.selected,
    required this.color,
    required this.softColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final Color softColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: selected ? softColor : Colors.white.withValues(alpha: .78),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color, width: selected ? 2.5 : 1),
      ),
      child: Row(
        children: [
          Icon(
            selected ? Icons.check_circle : Icons.radio_button_unchecked,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label, style: TextStyle(color: color, fontSize: 13)),
          ),
        ],
      ),
    ),
  );
}
