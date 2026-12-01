import 'package:eunora/features/focus/focus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _viewports = <Size>[Size(320, 640), Size(360, 800), Size(412, 915)];

FocusSessionPlan _plan() => FocusSessionPlan(
  preparation: FocusPreparation(
    activity: null,
    steps: const [
      FocusStep(id: 'task-1', title: 'Revisar el borrador'),
      FocusStep(id: 'task-2', title: 'Completar el documento'),
      FocusStep(id: 'task-3', title: 'Preparar la presentación'),
      FocusStep(id: 'task-4', title: 'Enviar a revisión'),
    ],
    suggestedFocusMinutes: 25,
    suggestedBreakMinutes: 5,
  ),
  focusMinutes: 25,
  breakMinutes: 5,
  quietNotificationsRequested: false,
);

void _useViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Rect _rect(WidgetTester tester, String key) =>
    tester.getRect(find.byKey(ValueKey<String>(key)));

void _expectSameRect(Rect before, Rect after) {
  expect(after.left, closeTo(before.left, 0.1));
  expect(after.top, closeTo(before.top, 0.1));
  expect(after.width, closeTo(before.width, 0.1));
  expect(after.height, closeTo(before.height, 0.1));
}

void main() {
  for (final size in _viewports) {
    final viewportLabel = '${size.width.toInt()}x${size.height.toInt()}';

    testWidgets('02.3: fondo estable al abrir Ver más en $viewportLabel', (
      tester,
    ) async {
      _useViewport(tester, size);
      await tester.pumpWidget(
        MaterialApp(home: EunoraFocusTimerPage(plan: _plan())),
      );
      await tester.pump();

      final toggle = find.byKey(const ValueKey('focus_tasks_toggle'));
      await tester.ensureVisible(toggle);
      await tester.pump();

      final imageBefore = _rect(tester, 'focus_timer_background_image');
      final gradientBefore = _rect(tester, 'focus_timer_background_gradient');

      await tester.tap(toggle);
      await tester.pump();

      _expectSameRect(
        imageBefore,
        _rect(tester, 'focus_timer_background_image'),
      );
      _expectSameRect(
        gradientBefore,
        _rect(tester, 'focus_timer_background_gradient'),
      );

      await tester.ensureVisible(find.text('Finalizar sesión'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('02.4: fondo estable al abrir Ver más en $viewportLabel', (
      tester,
    ) async {
      _useViewport(tester, size);
      await tester.pumpWidget(
        MaterialApp(home: EunoraFocusBreakPage(plan: _plan())),
      );
      await tester.pump();

      final toggle = find.byKey(const ValueKey('break_tasks_toggle'));
      await tester.ensureVisible(toggle);
      await tester.pump();

      final imageBefore = _rect(tester, 'focus_break_background_image');
      final gradientBefore = _rect(tester, 'focus_break_background_gradient');

      await tester.tap(toggle);
      await tester.pump();

      _expectSameRect(
        imageBefore,
        _rect(tester, 'focus_break_background_image'),
      );
      _expectSameRect(
        gradientBefore,
        _rect(tester, 'focus_break_background_gradient'),
      );

      await tester.ensureVisible(find.byKey(const ValueKey('break_finish')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
}
