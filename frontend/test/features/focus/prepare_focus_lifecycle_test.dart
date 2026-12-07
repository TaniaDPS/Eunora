import 'dart:async';

import 'package:eunora/features/focus/domain/focus_preparation.dart';
import 'package:eunora/features/focus/domain/focus_preparation_repository.dart';
import 'package:eunora/features/focus/pages/focus_timer_page.dart';
import 'package:eunora/features/focus/pages/prepare_focus_page.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class PendingPreparationRepository extends FocusPreparationRepository {
  final requests = <Completer<FocusPreparation>>[];
  final activities = <AgendaActivity?>[];
  final saved = <String>[];

  @override
  Future<FocusPreparation> load({AgendaActivity? activity}) {
    activities.add(activity);
    final request = Completer<FocusPreparation>();
    requests.add(request);
    return request.future;
  }

  void complete(int index, String text) => requests[index].complete(
    FocusPreparation(
      activity: activities[index],
      goalId: 'goal',
      steps: const [],
      suggestedFocusMinutes: index == 0 ? 25 : 40,
      suggestedBreakMinutes: index == 0 ? 5 : 8,
      suggestionExplanation: 'Fundamento $text',
      suggestionSource: 'rules',
      contextMessage: text,
      personalMessage: 'Texto local leído $index',
    ),
  );

  @override
  Future<void> saveMessage({
    AgendaActivity? activity,
    required String message,
  }) async {
    saved.add(message);
  }
}

void pause(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void resume(WidgetTester tester) {
  if (tester.binding.lifecycleState == AppLifecycleState.paused) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  }
  if (tester.binding.lifecycleState == AppLifecycleState.hidden) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  }
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

void main() {
  final activity = AgendaActivity(
    id: 'agenda-selected',
    startsAt: DateTime(2026, 11, 10, 9),
    title: 'Actividad vigente',
    category: AgendaCategory.study,
    completed: false,
  );

  Future<void> mount(
    WidgetTester tester,
    PendingPreparationRepository repository,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    resume(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      resume(tester);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraPrepareFocusPage(
          repository: repository,
          selectedActivity: activity,
          eligibleActivities: [activity],
        ),
      ),
    );
  }

  Finder duration(String name) => find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.label == 'Duración $name',
  );

  for (final preset in ['Profundo', 'Personalizado']) {
    testWidgets(
      'resume refresh preserves $preset, activity and the open local draft at 320px',
      (tester) async {
        final repository = PendingPreparationRepository();
        await mount(tester, repository);
        repository.complete(0, 'Mensaje inicial');
        await tester.pumpAndSettle();
        expect(find.text('Mensaje inicial'), findsOneWidget);
        if (preset == 'Personalizado') {
          await tester.tap(find.bySemanticsLabel('Personalizar duración'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextFormField).at(0), '17');
          await tester.enterText(find.byType(TextFormField).at(1), '4');
          await tester.tap(find.widgetWithText(TextButton, 'Guardar'));
          await tester.pumpAndSettle();
        } else {
          await tester.ensureVisible(duration(preset));
          await tester.pump();
          expect(duration(preset).hitTestable(), findsOneWidget);
          await tester.tap(duration(preset));
          await tester.pump();
        }
        final edit = find.byKey(const ValueKey('prepare_message_field'));
        await tester.ensureVisible(edit);
        await tester.pump();
        expect(edit.hitTestable(), findsOneWidget);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField),
          'BORRADOR EN EDICION',
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(find.text('Mensaje inicial'), findsNothing);
        expect(find.text('Fundamento Mensaje inicial'), findsNothing);
        expect(
          find.text(
            'Sugerencia orientativa: 25 min de enfoque + 5 min de descanso',
          ),
          findsNothing,
        );
        pause(tester);
        await tester.pump();
        expect(repository.requests, hasLength(1));
        resume(tester);
        resume(tester);
        await tester.pump();
        expect(repository.requests, hasLength(2));
        repository.complete(1, 'Mensaje actualizado');
        await tester.pumpAndSettle();
        expect(find.text('Mensaje actualizado'), findsOneWidget);
        expect(
          find.text(
            'Sugerencia orientativa: 40 min de enfoque + 8 min de descanso',
          ),
          findsOneWidget,
        );
        expect(find.text('BORRADOR EN EDICION'), findsOneWidget);
        await tester.tap(find.widgetWithText(TextButton, 'Guardar'));
        await tester.pumpAndSettle();
        expect(find.text('“BORRADOR EN EDICION”'), findsOneWidget);
        expect(repository.saved, ['BORRADOR EN EDICION']);
        expect(
          tester.widget<Semantics>(duration(preset)).properties.selected,
          true,
        );
        expect(
          find.text('17 min + 4 min de descanso'),
          preset == 'Personalizado' ? findsOneWidget : findsNothing,
        );
        expect(
          repository.activities.map((a) => a?.id),
          everyElement(activity.id),
        );
        expect(find.text('Actividad vigente'), findsOneWidget);
        expect(find.byType(EunoraFocusTimerPage), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'a pre-background response cannot overwrite the latest resumed result',
    (tester) async {
      final repository = PendingPreparationRepository();
      await mount(tester, repository);
      repository.complete(0, 'Inicial');
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      resume(tester);
      await tester.pump();
      expect(repository.requests, hasLength(2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      pause(tester);
      repository.complete(1, 'Respuesta obsoleta en segundo plano');
      await tester.pump();
      expect(find.text('Respuesta obsoleta en segundo plano'), findsNothing);
      resume(tester);
      await tester.pump();
      repository.complete(2, 'Vigente');
      await tester.pumpAndSettle();
      expect(find.text('Vigente'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      resume(tester);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      resume(tester);
      await tester.pump();
      repository.complete(4, 'Mas reciente');
      await tester.pumpAndSettle();
      repository.complete(3, 'Respuesta tardia');
      await tester.pumpAndSettle();
      expect(find.text('Mas reciente'), findsOneWidget);
      expect(find.text('Respuesta tardia'), findsNothing);
      expect(repository.requests, hasLength(5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('refresh failure keeps local choices and offers retry', (
    tester,
  ) async {
    final repository = PendingPreparationRepository();
    await mount(tester, repository);
    repository.complete(0, 'Inicial');
    await tester.pumpAndSettle();
    await tester.ensureVisible(duration('Profundo'));
    await tester.pump();
    expect(duration('Profundo').hitTestable(), findsOneWidget);
    await tester.tap(duration('Profundo'));
    await tester.pump();
    pause(tester);
    resume(tester);
    await tester.pump();
    repository.requests[1].completeError(StateError('Sin conexión'));
    await tester.pumpAndSettle();
    expect(find.text('Actividad vigente'), findsOneWidget);
    expect(
      tester.widget<Semantics>(duration('Profundo')).properties.selected,
      true,
    );
    expect(find.text('“Texto local leído 0”'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    await tester.ensureVisible(find.text('Reintentar'));
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    repository.complete(2, 'Recuperado');
    await tester.pumpAndSettle();
    expect(find.text('Recuperado'), findsOneWidget);
    expect(find.text('“Texto local leído 0”'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'dispose unregisters the observer and ignores pending completion',
    (tester) async {
      final repository = PendingPreparationRepository();
      await mount(tester, repository);
      final observer = tester.state(
        find.byType(EunoraPrepareFocusPage),
      ) as WidgetsBindingObserver;
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.removeObserver(observer), false);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      resume(tester);
      repository.complete(0, 'Despues de dispose');
      await tester.pumpAndSettle();
      expect(repository.requests, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
}
