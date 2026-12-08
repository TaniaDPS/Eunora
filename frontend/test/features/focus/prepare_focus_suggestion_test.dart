import 'package:eunora/features/focus/focus.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Suggestion implements FocusPreparationRepository {
  _Suggestion(
    this.focus,
    this.rest, {
    this.contextMessage,
    this.steps = const [],
  });
  final List<FocusStep> steps;
  final String? contextMessage;
  final int? focus;
  final int? rest;
  @override
  Future<FocusPreparation> load({AgendaActivity? activity}) async =>
      FocusPreparation(
        activity: activity,
        steps: steps,
        suggestedFocusMinutes: focus,
        suggestedBreakMinutes: rest,
        suggestionExplanation:
            'Detalle de la mediana de las sesiones completadas.',
        suggestionSource: 'rules',
        contextMessage: contextMessage,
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
          find.text('37 min de enfoque · 9 min de descanso'),
          findsOneWidget,
        );
        expect(find.textContaining('Detalle de la mediana'), findsNothing);
        await tester.tap(find.bySemanticsLabel('Duración Profundo'));
        await tester.pump();
        await tester.ensureVisible(find.text('¿Por qué este tiempo?'));
        await tester.tap(find.text('¿Por qué este tiempo?'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Eunora revisa tus sesiones completas'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Con al menos tres sesiones en dos días distintos',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('no cambia tu selección.'), findsOneWidget);
        expect(find.textContaining('Detalle de la mediana'), findsNothing);
        await tester.tap(find.text('Entendido'));
        await tester.pumpAndSettle();
        final preset = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Duración Profundo',
        );
        expect(tester.widget<Semantics>(preset).properties.selected, isTrue);
        expect(
          find.text('37 min de enfoque · 9 min de descanso'),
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
        findsNothing,
      );
      expect(find.text('Eunora te sugiere'), findsNothing);
      expect(find.text('¿Por qué este tiempo?'), findsNothing);
      expect(
        find.byKey(const ValueKey('prepare_suggestion_section')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('prepare_tasks_section')),
        findsOneWidget,
      );
      expect(find.text('Usar sugerencia'), findsNothing);
      expect(find.textContaining('null min'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('El mensaje contextual no depende de la duración sugerida', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraPrepareFocusPage(
          repository: _Suggestion(
            null,
            null,
            contextMessage: 'Cada paso cuenta',
          ),
          selectedActivity: null,
          eligibleActivities: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cada paso cuenta'), findsOneWidget);
    expect(find.text('Eunora te sugiere'), findsOneWidget);
    expect(find.text('¿Por qué este tiempo?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final steps in <List<FocusStep>>[
    const [],
    const [
      FocusStep(id: 'one', title: 'Revisar informe'),
      FocusStep(id: 'two', title: 'Preparar presentación'),
    ],
  ]) {
    testWidgets('Tarjeta de tareas con ${steps.length} elementos', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraPrepareFocusPage(
            repository: _Suggestion(null, null, steps: steps),
            selectedActivity: null,
            eligibleActivities: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('prepare_tasks_section'));
      expect(card, findsOneWidget);
      expect(
        find.ancestor(
          of: card,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).border != null,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Tareas de tu objetivo')),
        findsOneWidget,
      );
      expect(
        find.text('No hay tareas registradas para esta sesión.'),
        steps.isEmpty ? findsOneWidget : findsNothing,
      );
      for (final step in steps) {
        expect(
          find.descendant(
            of: card,
            matching: find.byKey(ValueKey('prepare_step_${step.id}')),
          ),
          findsOneWidget,
        );
      }
      expect(
        tester.getRect(card).bottom,
        lessThan(
          tester
              .getRect(find.byKey(const ValueKey('prepare_message_section')))
              .top,
        ),
      );
      expect(
        find.byKey(const ValueKey('prepare_start_focus')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
