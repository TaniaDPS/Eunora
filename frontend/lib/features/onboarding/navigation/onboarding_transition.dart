import 'package:flutter/material.dart';

/// Transición compartida del onboarding.
///
/// La pantalla nueva aparece con una transición corta de opacidad, escala y
/// desplazamiento. El movimiento lateral es intencionalmente pequeño: el
/// cambio de etapa se comunica principalmente mediante el indicador superior.
PageRoute<T> eunoraOnboardingRoute<T>({required WidgetBuilder builder}) {
  return PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 420),
    reverseTransitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final incoming = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );

      return FadeTransition(
        opacity: Tween<double>(begin: 0, end: 1).animate(incoming),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1).animate(incoming),
          child: child,
        ),
      );
    },
  );
}
