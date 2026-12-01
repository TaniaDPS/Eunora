import 'package:eunora/features/intentions/intentions.dart';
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
      'Bienestar emocional queda centrada en ${size.width}x${size.height}',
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

        final centerTile = find.byKey(
          const ValueKey('intention_centered_bienestar'),
        );
        final firstTile = find.byKey(const ValueKey('intention_area_redes'));
        final lastTile = find.byKey(const ValueKey('intention_area_bienestar'));
        final firstBounds = tester.getRect(firstTile);
        final finalBounds = tester.getRect(lastTile);
        final wrapperBounds = tester.getRect(centerTile);
        final left = 18.0;
        final right = size.width - 18.0;
        final expectedCenter = (left + right) / 2;
        expect(finalBounds.center.dx, closeTo(expectedCenter, 0.6));
        expect(wrapperBounds.width, closeTo(firstBounds.width, 0.6));
        expect(finalBounds.top, greaterThan(firstBounds.top));
        expect(find.text('Otro'), findsNothing);
        expect(
          find.byKey(const ValueKey('intention_custom_choice')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  // La tercera fila de categorías aumenta el contenido de 01.1. En un
  // dispositivo de 360x800, la última sugerencia puede quedar por debajo del
  // área desplazable. No se debe tocar hasta traerla a la zona visible: si
  // se hace, el tester podría pulsar accidentalmente 'Elegir intención'.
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
    await tapVisible(tester, 'intention_suggestion_2');
    expect(await repo.loadSelection(), isNull);

    await tapVisible(tester, 'intention_area_descanso');
    await tapVisible(tester, 'intention_suggestion_1');
    await tapVisible(tester, 'intention_area_redes');

    // La sugerencia de Redes que marcamos al principio sigue seleccionada.
    final selected = find.byKey(const ValueKey('intention_suggestion_2'));
    expect(
      find.descendant(
        of: selected,
        matching: find.byIcon(Icons.radio_button_checked),
      ),
      findsOneWidget,
    );
    final choose = find.byKey(const ValueKey('intention_choose'));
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
