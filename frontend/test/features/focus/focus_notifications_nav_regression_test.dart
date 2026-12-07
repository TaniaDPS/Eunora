import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/shared/widgets/eunora_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void useDesignViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Los iconos de la barra utilizan los assets compartidos reales', (
    tester,
  ) async {
    useDesignViewport(tester);
    Future<List<String>> iconsFor(int selectedIndex) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: EunoraBottomNav(
              selectedIndex: selectedIndex,
              onDestinationSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      return tester
          .widgetList<Image>(
            find.descendant(
              of: find.byType(EunoraBottomNav),
              matching: find.byType(Image),
            ),
          )
          .map((image) => (image.image as AssetImage).assetName)
          .toList();
    }

    const shared = 'assets/icons/navigation/';
    final home = await iconsFor(0);
    expect(home, [
      '${shared}home.png',
      '${shared}focus.png',
      '${shared}graph.png',
      '${shared}profile.png',
    ]);
    final focus = await iconsFor(1);
    expect(focus, [
      '${shared}home.png',
      '${shared}focus.png',
      '${shared}graph.png',
      '${shared}profile.png',
    ]);
    // La selección ahora se diferencia por el color, no por otro PNG.
    // Además de comprobar las rutas, cada imagen debe existir en el bundle.
    for (final path in {...home, ...focus}) {
      final bytes = await rootBundle.load(path);
      expect(bytes.lengthInBytes, greaterThan(100), reason: path);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Personalizado desplaza las secciones inferiores sin simular No molestar',
    (tester) async {
      useDesignViewport(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraPrepareFocusPage(
            repository: DemoFocusPreparationRepository(),
            selectedActivity: null,
            eligibleActivities: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final notification = find.byKey(
        const ValueKey('prepare_suggestion_section'),
      );
      final start = find.byKey(const ValueKey('prepare_start_focus'));
      expect(notification, findsOneWidget);
      expect(start, findsOneWidget);
      final originalNotificationY = tester.getTopLeft(notification).dy;
      final originalStartY = tester.getTopLeft(start).dy;

      await tester.tap(find.bySemanticsLabel('Personalizar duración'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '42');
      await tester.enterText(find.byType(TextFormField).last, '8');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      expect(find.text('Personalizado'), findsOneWidget);
      expect(
        tester.getTopLeft(notification).dy - originalNotificationY,
        greaterThan(0),
      );
      expect(tester.getTopLeft(start).dy, closeTo(originalStartY, .1));
      expect(start.hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(notification).dy,
        lessThan(tester.getTopLeft(find.text('Tareas de tu objetivo')).dy),
      );

      expect(
        find.byKey(const ValueKey('prepare_notifications_toggle')),
        findsNothing,
      );
      expect(find.textContaining('No molestar'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('02.2 no cruza sugerencia con las secciones inferiores', (
    tester,
  ) async {
    useDesignViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraPrepareFocusPage(
          repository: DemoFocusPreparationRepository(),
          selectedActivity: null,
          eligibleActivities: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final notification = find.byKey(
      const ValueKey('prepare_suggestion_section'),
    );
    final tasks = find.byKey(const ValueKey('prepare_tasks_section'));
    final message = find.byKey(const ValueKey('prepare_message_section'));
    final start = find.byKey(const ValueKey('prepare_start_focus'));

    Future<void> expectSeparated() async {
      final startBefore = tester.getRect(start);

      await tester.ensureVisible(
        find.byKey(const ValueKey('prepare_message_field')),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getBottomLeft(notification).dy,
        lessThan(tester.getTopLeft(tasks).dy),
      );
      expect(
        tester.getBottomLeft(tasks).dy,
        lessThanOrEqualTo(tester.getTopLeft(message).dy),
      );
      expect(message.hitTestable(), findsOneWidget);
      expect(start.hitTestable(), findsOneWidget);
      expect(tester.getRect(start), startBefore);
      expect(
        tester.getBottomLeft(message).dy,
        lessThanOrEqualTo(tester.getTopLeft(start).dy),
      );
      expect(
        tester
            .widgetList<ColoredBox>(find.byType(ColoredBox))
            .where((box) => box.color == const Color(0xFFD7E4E0)),
        isEmpty,
      );
    }

    await expectSeparated();
    await tester.ensureVisible(find.bySemanticsLabel('Personalizar duración'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Personalizar duración'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '42');
    await tester.enterText(find.byType(TextFormField).last, '8');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    await expectSeparated();
    expect(tester.takeException(), isNull);
  });
}
