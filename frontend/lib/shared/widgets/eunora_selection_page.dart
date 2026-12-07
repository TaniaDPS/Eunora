import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Presents the existing selection widgets in a large centered modal.
/// Dismissing without a value preserves the caller's current selection.
Future<T?> showEunoraSelectionPage<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  FocusScope.of(context).unfocus();
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: false,
    routeSettings: const RouteSettings(name: 'eunora_selection'),
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x66000000),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, animation, secondaryAnimation) => SafeArea(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 150),
        padding: MediaQuery.viewInsetsOf(context),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Keep the previous screen visible, even on smaller devices.
            // Existing selectors own their scrolling content and footer.
            final width = math.min(
              constraints.maxWidth * (constraints.maxWidth < 340 ? .95 : .92),
              440.0,
            );
            final height =
                constraints.maxHeight *
                (constraints.maxHeight < 600 ? .94 : .86);
            return Center(
              child: SizedBox(
                width: width,
                height: height,
                child: Material(
                  key: const ValueKey('eunora_selection_page'),
                  color: Colors.white,
                  elevation: 8,
                  borderRadius: BorderRadius.circular(24),
                  clipBehavior: Clip.antiAlias,
                  child: Builder(builder: builder),
                ),
              ),
            );
          },
        ),
      ),
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}
