import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Preserves the 360px Figma composition without stretching it vertically.
/// A short screen scrolls; a tall screen keeps the layout at its natural
/// proportions and leaves additional space for future dynamic content.
/// This is an interim adapter while individual screens migrate to fully
/// intrinsic layouts. Interactive rows/lists within the canvas are native.
class FocusCanvasViewport extends StatelessWidget {
  const FocusCanvasViewport({
    super.key,
    required this.child,
    required this.designHeight,
  });

  final Widget child;
  final double designHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = constraints.maxWidth / 360;
      final scaledHeight = designHeight * scale;
      return SingleChildScrollView(
        key: const ValueKey('focus_canvas_scroll'),
        physics: const ClampingScrollPhysics(),
        child: SizedBox(
          width: constraints.maxWidth,
          height: math.max(constraints.maxHeight, scaledHeight),
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: constraints.maxWidth,
              height: scaledHeight,
              child: FittedBox(
                fit: BoxFit.fill,
                child: SizedBox(width: 360, height: designHeight, child: child),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Lienzo de ancho de referencia 360 con **altura intrínseca**.
///
/// Ideal para pantallas cuyo contenido crece (mensajes, tareas, preferencias).
/// A diferencia de [FocusCanvasViewport], no recibe una altura calculada:
/// la determina el propio Column del contenido. El desplazamiento ocurre en
/// el eje vertical y la escala de ancho se mantiene uniforme.
class FocusIntrinsicCanvasViewport extends StatelessWidget {
  const FocusIntrinsicCanvasViewport({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Se limita la ampliación excesiva en tabletas, sin deformar el diseño.
      final displayWidth = math.min(constraints.maxWidth, 440.0);
      return SingleChildScrollView(
        key: const ValueKey('focus_intrinsic_scroll'),
        physics: const ClampingScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: displayWidth,
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.topCenter,
                child: SizedBox(width: 360, child: child),
              ),
            ),
          ),
        ),
      );
    },
  );
}
