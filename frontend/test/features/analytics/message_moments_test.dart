import 'package:eunora/features/home/home.dart';
import 'package:eunora/features/messages_interventions/messages_interventions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_product_p06_test.dart'
    show ProductHarness, ProductServer;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('two moments preserve a legacy deviation message when saved', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messages = EmptyMessagesInterventionsRepository();
    const message = EunoraMessage(
      id: 'legacy',
      text: 'Mi apoyo',
      active: true,
      triggers: {EunoraMessageTrigger.intentionDrift},
    );
    await messages.saveMessage(message);
    final h = ProductHarness(ProductServer());
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsMessageEditorPage(
          repository: messages,
          homeRepository: DemoHomeRepository(),
          goalsRepository: h.goals,
          onTabSelected: (_) {},
          message: message,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Al desviarme de mi intención'), findsNothing);
    expect(find.text('Mostrar en Inicio'), findsOneWidget);
    expect(find.text('Usar durante una intervención'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(2));
    expect(tester.widget<Switch>(find.byType(Switch).last).value, isTrue);
    final save = find.text('Guardar cambios');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final saved = (await messages.loadMessages()).single;
    expect(saved.triggers, contains(EunoraMessageTrigger.intervention));
    expect(saved.triggers, contains(EunoraMessageTrigger.intentionDrift));
    expect(saved.triggers, isNot(contains(EunoraMessageTrigger.home)));
  });
}
