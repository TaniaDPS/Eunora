import 'package:eunora/features/onboarding/onboarding.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('permite elegir preferencias y las entrega al continuar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    EunoraAccompanimentPreferences? submitted;
    final changes = <EunoraAccompanimentPreferences>[];

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingAccompanimentPage(
          onPreferencesChanged: changes.add,
          onFinished: (context, preferences) => submitted = preferences,
        ),
      ),
    );

    expect(find.text('¿Cómo quieres que te\nacompañe?'), findsOneWidget);
    expect(find.text('Equilibrada'), findsOneWidget);

    await tester.tap(find.byKey(const Key('frequency-frequent')));
    await tester.pumpAndSettle();
    final sleepFinder = find.byKey(const Key('intention-sleep'));
    await Scrollable.ensureVisible(
      tester.element(sleepFinder),
      alignment: 0.45,
    );
    await tester.pumpAndSettle();
    await tester.tap(sleepFinder);
    await tester.pumpAndSettle();
    final selectedIntention = tester.widget<Text>(find.text('Sueño'));
    expect(selectedIntention.style?.fontWeight, FontWeight.w500);
    final emotionFinder = find.byKey(const Key('emotion-toggle'));
    await Scrollable.ensureVisible(
      tester.element(emotionFinder),
      alignment: 0.45,
    );
    await tester.pumpAndSettle();
    await tester.tap(emotionFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('accompaniment-continue-button')));

    expect(changes, hasLength(3));
    expect(submitted, isNotNull);
    expect(submitted!.frequency, EunoraSuggestionFrequency.frequent);
    expect(submitted!.intention, EunoraCareIntention.sleep);
    expect(submitted!.emotionLoggingEnabled, isFalse);
  });

  testWidgets('se adapta a una pantalla compacta sin desbordarse', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(home: EunoraOnboardingAccompanimentPage()),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('accompaniment-continue-button')),
      findsOneWidget,
    );

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();

    expect(find.text('Registro emocional diario'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la flecha ejecuta la acción de volver', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var wentBack = false;

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingAccompanimentPage(onBack: () => wentBack = true),
      ),
    );

    await tester.tap(find.byKey(const Key('accompaniment-back-button')));

    expect(wentBack, isTrue);
  });

  testWidgets('aprovecha el ancho y centra el encabezado', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(home: EunoraOnboardingAccompanimentPage()),
    );

    final continueFinder = find.byKey(
      const Key('accompaniment-continue-button'),
    );
    expect(tester.getTopLeft(continueFinder).dx, 24);
    expect(tester.getSize(continueFinder).width, 345);

    final heading = tester.widget<Text>(
      find.text('¿Cómo quieres que te\nacompañe?'),
    );
    expect(heading.textAlign, TextAlign.center);
    expect(tester.takeException(), isNull);
  });
}
