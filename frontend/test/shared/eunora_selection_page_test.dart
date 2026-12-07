import 'package:eunora/shared/widgets/eunora_selection_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final size in [const Size(360, 800), const Size(320, 560)]) {
    testWidgets('Modal centrado y cancelable en $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? result = 'anterior';
      var backgroundTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => backgroundTaps++,
                    child: const Text('Pantalla anterior'),
                  ),
                  TextButton(
                    onPressed: () async {
                      result = await showEunoraSelectionPage<String>(
                        context: context,
                        builder: (context) => Column(
                          children: [
                            const Text('Elige una opción'),
                            Expanded(
                              child: ListView.builder(
                                itemCount: 40,
                                itemBuilder: (_, i) => ListTile(
                                  title: Text('Opción $i'),
                                  onTap: () => Navigator.pop(context, '$i'),
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context, 'ok'),
                              child: const Text('Confirmar'),
                            ),
                          ],
                        ),
                      );
                    },
                    child: const Text('Abrir selector'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final modal = find.byKey(const ValueKey('eunora_selection_page'));
      Future<void> open() async {
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
      }

      await open();
      final rect = tester.getRect(modal);
      expect(rect.center.dx, closeTo(size.width / 2, 1));
      expect(rect.center.dy, closeTo(size.height / 2, 1));
      expect(rect.left, greaterThan(0));
      expect(rect.top, greaterThan(0));
      expect(rect.right, lessThan(size.width));
      expect(rect.bottom, lessThan(size.height));
      expect(rect.height, greaterThan(size.height * .8));
      expect(find.text('Pantalla anterior'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(
        tester.widget<Material>(modal).borderRadius,
        BorderRadius.circular(24),
      );
      await tester.scrollUntilVisible(
        find.text('Opción 39'),
        250,
        scrollable: find.descendant(
          of: modal,
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Confirmar').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Opción 39'));
      await tester.pumpAndSettle();
      expect(result, '39');

      await open();
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(backgroundTaps, 0);
      expect(modal, findsNothing);

      await open();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(modal, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
