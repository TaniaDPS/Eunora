import 'package:flutter/material.dart';

/// Responsive bottom navigation with one accessible hit target per tab.
/// The icon/text belong to the same InkWell, so taps on labels work too.
class EunoraBottomNav extends StatelessWidget {
  const EunoraBottomNav({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  static const _teal = Color(0xFF176B66);
  static const _muted = Color(0xFF667980);
  static const _icons = 'assets/icons/navigation/';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.hasBoundedWidth ? constraints.maxWidth : 360.0;
      return SizedBox(
        width: width,
        height: 56,
        child: Semantics(
          label: 'Barra de navegación principal',
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: Color(0xF9F7FAF9),
              border: Border(top: BorderSide(color: Color(0xFFD7E4E0))),
            ),
            child: Row(
              children: [
                _item(0, 'Inicio', '${_icons}home.png', width: 28, height: 28),
                _item(
                  1,
                  'Enfoque',
                  '${_icons}focus.png',
                  width: 28,
                  height: 28,
                ),
                _item(
                  2,
                  'Analítica',
                  '${_icons}graph.png',
                  width: 32,
                  height: 32,
                ),
                _item(
                  3,
                  'Perfil',
                  '${_icons}profile.png',
                  width: 28,
                  height: 28,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _item(
    int index,
    String label,
    String image, {
    required double width,
    required double height,
  }) => Expanded(
    child: Semantics(
      button: true,
      selected: selectedIndex == index,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('nav_tab_$index'),
          onTap: () => onDestinationSelected(index),
          // Evita que el resaltado de foco/tap quede congelado en una pestaña
          // cuando Android conserva el foco después de cambiar de pantalla.
          overlayColor: WidgetStateProperty.all(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                height: 36,
                child: Image.asset(
                  image,
                  width: width,
                  height: height,
                  fit: BoxFit.contain,
                  color: selectedIndex == index ? _teal : _muted,
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selectedIndex == index ? _teal : _muted,
                  fontSize: 10,
                  fontFamily: 'Inter',
                  height: 1.15,
                  fontWeight: selectedIndex == index
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
