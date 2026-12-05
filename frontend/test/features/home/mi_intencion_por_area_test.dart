import 'package:eunora/features/intentions/intentions.dart';
import 'package:eunora/features/onboarding/pages/onboarding_accompaniment_page.dart';
import 'package:eunora/features/onboarding/widgets/onboarding_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('Las únicas áreas del catálogo son las cinco predeterminadas', () {
    expect(intentionAreas.map((area) => area.id).toList(), [
      'redes',
      'enfoque',
      'descanso',
      'organizacion',
      'bienestar',
    ]);
    expect(
      intentionAreas.every((area) => area.suggestions.length == 3),
      isTrue,
    );
    expect(findIntentionArea('otro'), isNull);
  });

  test(
    'El repositorio no admite categorías ni textos personalizados',
    () async {
      final repository = InMemoryIntentionRepository();
      await expectLater(
        repository.saveSelection(
          const IntentionSelection(
            categoryId: 'otro',
            title: 'Mi propia intención',
          ),
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.saveSelection(
          const IntentionSelection(
            categoryId: 'descanso',
            title: 'Texto escrito por mí',
          ),
        ),
        throwsArgumentError,
      );
      expect(await repository.loadSelection(), isNull);
      await repository.saveSelection(
        const IntentionSelection(
          categoryId: 'bienestar',
          title: 'Tratarme con más paciencia',
        ),
      );
      expect((await repository.loadSelection())?.categoryId, 'bienestar');
    },
  );

  test('La intención DEMO se reinicia con una nueva instancia', () async {
    final first = InMemoryIntentionRepository();
    await first.saveSelection(
      const IntentionSelection(
        categoryId: 'descanso',
        title: 'Desconectarme para recuperar energía',
      ),
    );
    expect((await first.loadSelection())?.categoryId, 'descanso');
    final second = InMemoryIntentionRepository();
    expect(await second.loadSelection(), isNull);
  });

  for (final size in <Size>[
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets(
      'Selector compartido de las cinco áreas se adapta en ${size.width}x${size.height}',
      (tester) async {
        setViewport(tester, size);
        await tester.pumpWidget(
          MaterialApp(
            home: EunoraMiIntencionPage(
              repository: InMemoryIntentionRepository(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(EunoraOnboardingAccompanimentPage), findsOneWidget);
        expect(find.byType(EunoraOnboardingProgress), findsNothing);
        for (final area in ['focus', 'appTime', 'sleep', 'emotions', 'goals']) {
          expect(find.byKey(ValueKey('intention-$area')), findsOneWidget);
        }
        expect(
          find.widgetWithText(ElevatedButton, 'Elegir intención'),
          findsOneWidget,
        );
        expect(find.text('Otro'), findsNothing);
        expect(
          find.byKey(const ValueKey('intention_custom_choice')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  // Bring the shared selector controls into view before tapping.
  Future<void> tapVisible(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await Scrollable.ensureVisible(
      tester.element(finder),
      alignment: 0.35,
      duration: Duration.zero,
    );
    await tester.pumpAndSettle();
    expect(
      finder.hitTestable(),
      findsOneWidget,
      reason: 'El control $key debe poder recibir el toque.',
    );
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('Cada área conserva su sugerencia marcada al regresar', (
    tester,
  ) async {
    setViewport(tester, const Size(360, 800));
    final repo = InMemoryIntentionRepository();
    await tester.pumpWidget(
      MaterialApp(home: EunoraMiIntencionPage(repository: repo)),
    );
    await tester.pumpAndSettle();
    // Elegir en el área Redes una sugerencia que queda debajo del primer
    // pliegue, sin activar por error el botón fijo de la parte inferior.
    await tapVisible(tester, 'onboarding-statement-2');
    expect(await repo.loadSelection(), isNull);

    await tapVisible(tester, 'intention-sleep');
    await tapVisible(tester, 'onboarding-statement-1');
    await tapVisible(tester, 'intention-appTime');

    // La sugerencia de Redes que marcamos al principio sigue seleccionada.
    final selected = find.byKey(const ValueKey('onboarding-statement-2'));
    expect(
      find.descendant(
        of: selected,
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.selected == true,
        ),
      ),
      findsOneWidget,
    );
    final choose = find.widgetWithText(ElevatedButton, 'Elegir intención');
    expect(choose.hitTestable(), findsOneWidget);
    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect((await repo.loadSelection())?.categoryId, 'redes');
    expect(
      (await repo.loadSelection())?.title,
      'Desconectarme cuando necesite descansar',
    );
    expect(tester.takeException(), isNull);
  });
}
