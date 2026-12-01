import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/features/intentions/intentions.dart';
import 'package:eunora/app/eunora_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Los repositorios demo explícitos se aíslan por sesión', () async {
    final first = AppDependencies(homeRepository: DemoHomeRepository());
    expect(first.intentionRepository, isA<InMemoryIntentionRepository>());
    await first.intentionRepository.saveSelection(
      const IntentionSelection(
        categoryId: 'descanso',
        title: 'Desconectarme para recuperar energía',
      ),
    );
    expect(
      (await first.homeRepository.loadToday()).currentIntention?.title,
      'Desconectarme para recuperar energía',
    );

    final second = AppDependencies(homeRepository: DemoHomeRepository());
    expect(second.intentionRepository, isNot(same(first.intentionRepository)));
    expect(await second.intentionRepository.loadSelection(), isNull);
  });

  test('Dependencias manuales funcionan sin plugins nativos', () async {
    final dependencies = AppDependencies(homeRepository: DemoHomeRepository());
    expect(
      (await dependencies.homeRepository.loadToday()).currentIntention?.title,
      'Reducir mi tiempo en redes',
    );
    await dependencies.intentionRepository.saveSelection(
      const IntentionSelection(
        categoryId: 'descanso',
        title: 'Dar espacio a mis momentos de descanso',
      ),
    );
    expect(
      (await dependencies.homeRepository.loadToday()).currentIntention?.title,
      'Dar espacio a mis momentos de descanso',
    );
  });

  testWidgets('Inicio se estabiliza sin preparar SharedPreferences', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dependencies = AppDependencies(homeRepository: DemoHomeRepository());
    await tester.pumpWidget(EunoraApp(dependencies: dependencies));
    await tester.pumpAndSettle();

    expect(find.text('Cargando tu día...'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Reducir mi tiempo en redes'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
