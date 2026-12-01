import 'package:eunora/features/focus/focus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

FocusSessionPlan plan() => FocusSessionPlan(
  preparation: FocusPreparation(
    activity: null,
    steps: const [],
    suggestedFocusMinutes: 1,
    suggestedBreakMinutes: 1,
  ),
  focusMinutes: 1,
  breakMinutes: 1,
  quietNotificationsRequested: false,
);

void main() {
  for (final rest in [false, true]) {
    testWidgets(
      '${rest ? "Rest" : "Focus"} stays running after leaving Eunora',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            home: rest
                ? EunoraFocusBreakPage(plan: plan())
                : EunoraFocusTimerPage(plan: plan()),
          ),
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1150)),
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text(rest ? 'Pausar descanso' : 'Pausar sesión'),
          findsOneWidget,
        );
        expect(
          find.text(rest ? 'Reanudar descanso' : 'Reanudar sesión'),
          findsNothing,
        );
        expect(find.text('01:00'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
