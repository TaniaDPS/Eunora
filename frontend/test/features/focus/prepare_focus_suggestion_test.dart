import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Suggestion implements FocusPreparationRepository {
  _Suggestion(this.focus, this.rest);
  final int? focus;
  final int? rest;
  @override
  Future<FocusPreparation> load({AgendaActivity? activity}) async =>
      FocusPreparation(
        activity: activity,
        steps: [],
        suggestedFocusMinutes: focus,
        suggestedBreakMinutes: rest,
        suggestionExplanation:
            'Detalle de la mediana de las sesiones completadas.',
        suggestionSource: 'rules',
      );
  @override
  Future<void> saveMessage({
    AgendaActivity? activity,
    required String message,
  }) async {}
}

void main() {
  for (final width in [320.0, 360.0]) {
    testWidgets(
      'dynamic guidance and secondary methodology preserve selected duration at $width px',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            home: EunoraPrepareFocusPage(
              repository: _Suggestion(37, 9),
              selectedActivity: null,
              eligibleActivities: [],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Sugerencia orientativa: 37 min de enfoque + 9 min de descanso',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Detalle de la mediana'), findsNothing);
        await tester.tap(find.bySemanticsLabel('Duración Profundo'));
        await tester.pump();
        await tester.ensureVisible(find.text('Cómo se calcula'));
        await tester.tap(find.text('Cómo se calcula'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Es una orientación basada en reglas.'),
          findsOneWidget,
        );
        expect(find.textContaining('Detalle de la mediana'), findsOneWidget);
        await tester.tap(find.text('Entendido'));
        await tester.pumpAndSettle();
        final preset = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Duración Profundo',
        );
        expect(tester.widget<Semantics>(preset).properties.selected, isTrue);
        expect(
          find.text(
            'Sugerencia orientativa: 37 min de enfoque + 9 min de descanso',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final values in [(null, 5), (25, null), (null, null)]) {
    testWidgets('incomplete suggestion $values does not invent durations', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraPrepareFocusPage(
            repository: _Suggestion(values.$1, values.$2),
            selectedActivity: null,
            eligibleActivities: [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Aún no hay suficiente historial para sugerir una duración'),
        findsOneWidget,
      );
      expect(find.textContaining('Sugerencia orientativa:'), findsNothing);
      expect(find.textContaining('null min'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
