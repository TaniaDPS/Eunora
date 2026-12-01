import 'package:eunora/features/onboarding/onboarding.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la transición compartida conserva el ritmo del deslizamiento', () {
    final route = eunoraOnboardingRoute<void>(
      builder: (_) => const SizedBox.shrink(),
    );

    expect(route.transitionDuration, const Duration(milliseconds: 420));
    expect(route.reverseTransitionDuration, const Duration(milliseconds: 320));
  });

  testWidgets('bienvenida y funciones no desbordan en 320 por 640', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final pages = <String, Widget>{
      'bienvenida': const EunoraOnboardingWelcomePage(),
      'funciones': const EunoraOnboardingFeaturesPage(),
    };

    for (final entry in pages.entries) {
      await tester.pumpWidget(MaterialApp(home: entry.value));
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: 'La pantalla "${entry.key}" se desbordó en 320 x 640.',
      );
    }
  });

  testWidgets('las tipografías visibles respetan el mínimo legible', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: EunoraOnboardingFeaturesPage()),
    );

    final explicitSizes = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.style?.fontSize)
        .whereType<double>();

    expect(explicitSizes, isNotEmpty);
    expect(explicitSizes.every((size) => size >= 12), isTrue);
  });

  testWidgets('el indicador anima la cápsula hacia la etapa actual', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: EunoraOnboardingProgress(currentStep: 3)),
      ),
    );

    final previous = find.byKey(const ValueKey('onboarding-progress-step-2'));
    final current = find.byKey(const ValueKey('onboarding-progress-step-3'));

    expect(tester.getSize(previous).width, 20);
    expect(tester.getSize(current).width, 7);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(tester.getSize(previous).width, 7);
    expect(tester.getSize(current).width, 20);
  });

  testWidgets('cuenta centra el progreso y preserva el fondo', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingAccountChoicePage(
          onCreateAccount: () {},
          onSignIn: () {},
          onContinueWithoutAccount: () {},
        ),
      ),
    );

    final progress = find.byType(EunoraOnboardingProgress);
    expect(tester.getCenter(progress).dx, moreOrLessEquals(180, epsilon: 0.5));

    final background = tester.widget<Image>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName.endsWith(
              '06_botanical_background_onboarding.png',
            ),
      ),
    );
    expect(background.fit, BoxFit.cover);
  });
}
