import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/focus/data/demo/demo_focus_preparation_repository.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/focus/domain/focus_session_plan.dart';
import 'package:eunora/features/focus/domain/focus_preparation.dart';
import 'package:eunora/features/focus/domain/focus_session_progress.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';

void main() {
  test(
    'Al iniciar una nueva sesión se conservan las tareas por actividad',
    () async {
      final repository = DemoFocusPreparationRepository();
      final activities = (await DemoHomeRepository().loadToday()).activities;
      final project = activities.firstWhere((a) => a.id == 'demo-proyecto');
      final meeting = activities.firstWhere((a) => a.id == 'demo-reunion');
      final store = InMemoryFocusTaskCompletionStore();

      FocusSessionPlan planFor(FocusPreparation preparation) =>
          FocusSessionPlan(
            preparation: preparation,
            focusMinutes: 30,
            breakMinutes: 10,
            quietNotificationsRequested: false,
          );

      final firstPlan = planFor(await repository.load(activity: project));
      final first = FocusSessionProgress(firstPlan, taskCompletionStore: store);
      expect(first.currentStepTitle, 'Revisar el borrador');
      first.toggleStep('paso-borrador');
      first.toggleStep('paso-documento');

      final nextPlan = planFor(await repository.load(activity: project));
      final next = FocusSessionProgress(nextPlan, taskCompletionStore: store);
      expect(next.completedSteps, 2);
      expect(next.currentStepTitle, 'Preparar la presentación');
      expect(next.pendingSteps.length, 2);
      expect(next.completedStepList.length, 2);
      expect(next.completedBlocks, 0); // Los bloques son por sesión.

      next.toggleStep('paso-borrador');
      expect(first.isStepCompleted('paso-borrador'), isFalse);
      expect(next.completedSteps, 1);

      expect(store.isCompleted('otro-objetivo', 'paso-documento'), isFalse);

      // Una actividad distinta no hereda sus tareas.
      final otherPlan = planFor(await repository.load(activity: meeting));
      final other = FocusSessionProgress(otherPlan, taskCompletionStore: store);
      expect(other.completedSteps, 0);
      expect(other.pendingSteps, isEmpty);
    },
  );

  testWidgets(
    '02.2 identifica completadas previamente y prioriza las pendientes',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = InMemoryFocusTaskCompletionStore()
        ..setCompleted('demo-proyecto', 'paso-borrador', true);
      await tester.pumpWidget(
        EunoraApp(
          dependencies: AppDependencies(
            homeRepository: DemoHomeRepository(),
            focusPreparationRepository: DemoFocusPreparationRepository(),
            taskCompletionStore: store,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usar actividad'));
      await tester.pumpAndSettle();

      expect(find.text('3 pendientes · 1 completada'), findsOneWidget);
      expect(find.text('Completar el documento'), findsOneWidget);
      expect(store.isCompleted('demo-proyecto', 'paso-borrador'), isTrue);
    },
  );
  testWidgets('Marcar tarea en 02.5 se refleja en una sesión nueva en 02.2', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = InMemoryFocusTaskCompletionStore();
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          focusPreparationRepository: DemoFocusPreparationRepository(),
          taskCompletionStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar actividad'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Iniciar enfoque'));
    await tester.tap(find.text('Iniciar enfoque'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Enfoque en curso'), findsOneWidget);

    await tester.tap(find.text('Finalizar sesión'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Finalizar'));
    await tester.pumpAndSettle();
    expect(find.text('Sesión finalizada'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('result_step_paso-borrador')));
    await tester.pumpAndSettle();
    expect(store.isCompleted('demo-proyecto', 'paso-borrador'), isTrue);

    await tester.tap(find.byKey(const ValueKey('result_finish')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar actividad'));
    await tester.pumpAndSettle();
    expect(find.text('3 pendientes · 1 completada'), findsOneWidget);
    expect(find.text('Completar el documento'), findsOneWidget);
  });
}
