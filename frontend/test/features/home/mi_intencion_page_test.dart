import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/features/intentions/intentions.dart';
import 'package:eunora/features/onboarding/pages/onboarding_accompaniment_page.dart';
import 'package:eunora/features/onboarding/widgets/onboarding_progress.dart';
import 'package:eunora/features/home/data/intention_backed_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('La intención predeterminada elegida se refleja en Inicio', () async {
    final intentions = InMemoryIntentionRepository();
    final home = IntentionBackedHomeRepository(
      baseRepository: DemoHomeRepository(),
      intentionRepository: intentions,
    );
    expect(
      (await home.loadToday()).currentIntention?.title,
      'Reducir mi tiempo en redes',
    );
    await intentions.saveSelection(
      const IntentionSelection(
        categoryId: 'descanso',
        title: 'Dar espacio a mis momentos de descanso',
      ),
    );
    expect(
      (await home.loadToday()).currentIntention?.title,
      'Dar espacio a mis momentos de descanso',
    );
  });

  testWidgets('01.1: cambiar de área y elegir sugerencia', (tester) async {
    viewport(tester, const Size(360, 800));
    final intentions = InMemoryIntentionRepository();
    await tester.pumpWidget(
      MaterialApp(home: EunoraMiIntencionPage(repository: intentions)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mi intención'), findsOneWidget);
    expect(find.byType(EunoraOnboardingAccompanimentPage), findsOneWidget);
    expect(find.byType(EunoraOnboardingProgress), findsNothing);
    await tester.tap(find.byKey(const ValueKey('intention-sleep')));
    await tester.pumpAndSettle();
    final suggestion = find.byKey(const ValueKey('onboarding-statement-1'));
    await tester.ensureVisible(suggestion);
    await tester.tap(suggestion);
    await tester.pump();
    expect(find.byKey(const ValueKey('intention_save')), findsNothing);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Elegir intención'));
    await tester.pumpAndSettle();

    final selected = await intentions.loadSelection();
    expect(selected?.categoryId, 'descanso');
    expect(selected?.title, 'Desconectarme para recuperar energía');
    expect(tester.takeException(), isNull);
  });

  testWidgets('01.1 muestra solo sugerencias predeterminadas', (tester) async {
    viewport(tester, const Size(320, 640));
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraMiIntencionPage(repository: InMemoryIntentionRepository()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Otro'), findsNothing);
    expect(find.text('Escribir mi propia intención'), findsNothing);
    expect(find.byKey(const ValueKey('intention_custom_choice')), findsNothing);
    expect(find.byKey(const ValueKey('intention_custom_text')), findsNothing);
    expect(find.byKey(const ValueKey('intention_save')), findsNothing);
    expect(
      find.widgetWithText(ElevatedButton, 'Elegir intención'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inicio abre 01.1 y actualiza tarjeta al elegir', (tester) async {
    viewport(tester, const Size(360, 800));
    final intentions = InMemoryIntentionRepository();
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          intentionRepository: intentions,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home_current_intention')));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraMiIntencionPage), findsOneWidget);
    final suggestion = find.byKey(const ValueKey('onboarding-statement-1'));
    await tester.ensureVisible(suggestion);
    await tester.tap(suggestion);
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Elegir intención'));
    await tester.pumpAndSettle();

    expect(find.byType(EunoraMiIntencionPage), findsNothing);
    expect(
      find.text('Cuidar el tiempo que paso en el teléfono'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Volver conserva la intención guardada sin confirmar', (
    tester,
  ) async {
    viewport(tester, const Size(360, 800));
    final intentions = InMemoryIntentionRepository();
    await intentions.saveSelection(
      const IntentionSelection(
        categoryId: 'enfoque',
        title: 'Estudiar con más calma y atención',
      ),
    );
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          intentionRepository: intentions,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home_current_intention')));
    await tester.pumpAndSettle();
    expect(find.text('Estudiar con más calma y atención'), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Elegir intención'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('intention-sleep')));
    await tester.pumpAndSettle();
    final choice = find.byKey(const ValueKey('onboarding-statement-0'));
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.pumpAndSettle();
    final back = find.byKey(const ValueKey('accompaniment-back-button'));
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(
      (await intentions.loadSelection())?.title,
      'Estudiar con más calma y atención',
    );
    expect(find.byType(EunoraMiIntencionPage), findsNothing);
  });

  for (final size in <Size>[
    const Size(320, 640),
    const Size(360, 800),
    const Size(412, 915),
  ]) {
    testWidgets('01.1 responde correctamente en ${size.width}x${size.height}', (
      tester,
    ) async {
      viewport(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraMiIntencionPage(
            repository: InMemoryIntentionRepository(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(ElevatedButton, 'Elegir intención'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('intention_save')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
