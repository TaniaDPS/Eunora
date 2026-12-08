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

    expect(find.text('¿Qué quieres cuidar?'), findsOneWidget);
    expect(find.byKey(const Key('frequency-balanced')), findsNothing);
    final sleepFinder = find.byKey(const Key('intention-sleep'));
    await Scrollable.ensureVisible(
      tester.element(sleepFinder),
      alignment: 0.45,
    );
    await tester.pumpAndSettle();
    await tester.tap(sleepFinder);
    await tester.pumpAndSettle();
    final selectedIntention = tester.widget<Text>(
      find.descendant(of: sleepFinder, matching: find.text('Sueño')),
    );
    expect(selectedIntention.style?.fontWeight, FontWeight.w500);
    final statement = find.byKey(const Key('onboarding-statement-1'));
    await tester.ensureVisible(statement);
    await tester.tap(statement);
    await tester.pumpAndSettle();
    final next = find.byKey(const Key('accompaniment-continue-button'));
    await tester.tap(next);
    await tester.pump();
    final heading = find.text('¿Cómo quieres que te acompañe?');
    final options = find.text('Frecuencia de sugerencias');
    final headingPosition = tester.getTopLeft(heading);
    final optionsPosition = tester.getTopLeft(options);
    await tester.pump(const Duration(milliseconds: 140));
    expect(tester.getTopLeft(heading), headingPosition);
    expect(tester.getTopLeft(options), optionsPosition);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(heading), headingPosition);
    expect(tester.getTopLeft(options), optionsPosition);
    expect(find.text('¿Cómo quieres que te acompañe?'), findsOneWidget);
    expect(find.text('Equilibrada'), findsOneWidget);
    await tester.tap(find.byKey(const Key('frequency-frequent')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('accompaniment-back-button')));
    await tester.pumpAndSettle();
    expect(find.text('Desconectarme para recuperar energía'), findsOneWidget);
    expect(
      tester
          .widget<Semantics>(
            find
                .descendant(of: statement, matching: find.byType(Semantics))
                .first,
          )
          .properties
          .selected,
      isTrue,
    );
    await tester.tap(next);
    await tester.pumpAndSettle();
    final emotionFinder = find.byKey(const Key('emotion-toggle'));
    await Scrollable.ensureVisible(
      tester.element(emotionFinder),
      alignment: 0.45,
    );
    await tester.pumpAndSettle();
    await tester.tap(emotionFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('accompaniment-continue-button')));

    expect(changes, hasLength(4));
    expect(submitted, isNotNull);
    expect(submitted!.frequency, EunoraSuggestionFrequency.frequent);
    expect(submitted!.intention, EunoraCareIntention.sleep);
    expect(submitted!.intentionTitle, 'Desconectarme para recuperar energía');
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

    final first = find.byKey(const Key('onboarding-statement-0'));
    await tester.ensureVisible(first);
    await tester.tap(first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('accompaniment-continue-button')));
    await tester.pumpAndSettle();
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

  testWidgets('aprovecha el ancho y alinea el encabezado como la referencia', (
    tester,
  ) async {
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

    final heading = tester.widget<Text>(find.text('¿Qué quieres cuidar?'));
    expect(heading.textAlign, TextAlign.center);
    expect(tester.takeException(), isNull);
  });

  testWidgets('las dos etapas API caben y muestran la intención completa', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: EunoraOnboardingAccompanimentPage(showEmotionLogging: false),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = find.descendant(
      of: find.byKey(const Key('accompaniment-scroll')),
      matching: find.byType(Scrollable),
    );
    final next = find.byKey(const Key('accompaniment-continue-button'));
    for (final area in ['focus', 'appTime', 'sleep', 'emotions', 'goals']) {
      await tester.tap(find.byKey(Key('intention-$area')));
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scroll).position.maxScrollExtent, 0);
      final first = find.byKey(const Key('onboarding-statement-0'));
      expect(
        find.descendant(of: first, matching: find.byType(Image)),
        findsOneWidget,
      );
      expect(
        tester.getRect(first).bottom,
        lessThan(tester.getTopLeft(next).dy),
      );
    }
    await tester.tap(find.byKey(const Key('onboarding-statement-1')));
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    final summary = find.byKey(const Key('onboarding-intention-summary'));
    final title = find.descendant(
      of: summary,
      matching: find.text('Avanzar paso a paso hacia mis objetivos'),
    );
    expect(title, findsOneWidget);
    expect(tester.widget<Text>(title).maxLines, isNull);
    expect(find.text('Guardar y continuar'), findsOneWidget);
    expect(tester.state<ScrollableState>(scroll).position.maxScrollExtent, 0);
    expect(
      tester.getRect(summary).bottom,
      lessThan(tester.getTopLeft(next).dy),
    );
    expect(tester.takeException(), isNull);
  });
}
