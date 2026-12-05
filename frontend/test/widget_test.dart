import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/habits/habits.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';

void main() {
  void setDesignViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Inicio con datos demo reproduce los textos del frame Figma', (
    tester,
  ) async {
    setDesignViewport(tester);
    final today = DateTime(2026, 10, 30);
    final habits = DemoHabitRepository(today: today);
    final home = DemoHomeRepository(date: today, habitRepository: habits);
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(
          homeRepository: home,
          habitRepository: habits,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hola, Alex'), findsOneWidget);
    expect(find.text('Reducir mi tiempo en redes'), findsOneWidget);
    expect(
      find.text('1/2'),
      findsOneWidget,
    ); // Incluye el hábito flexible, como el resumen API.
    expect(find.text('4.5 h'), findsOneWidget);
    expect(find.text('Rutina de mañana'), findsOneWidget);
    expect(find.text('Mi agenda de hoy'), findsOneWidget);
  });

  testWidgets('Inicio vacío no muestra valores inventados', (tester) async {
    setDesignViewport(tester);
    await tester.pumpWidget(
      EunoraApp(
        dependencies: AppDependencies(homeRepository: EmptyHomeRepository()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hola'), findsOneWidget);
    expect(find.text('Aún no tienes una intención'), findsOneWidget);
    expect(
      find.text('No tienes actividades programadas para hoy'),
      findsOneWidget,
    );
    expect(find.text('4.5 h'), findsNothing);
    expect(find.text('3/3'), findsNothing);
    expect(find.text('Reducir mi tiempo en redes'), findsNothing);
    expect(find.text('—'), findsNWidgets(3));
    expect(find.text('Mis objetivos'), findsOneWidget);
    final count = find.byKey(const ValueKey('home_active_goal_count'));
    expect(tester.widget<Text>(count).data, '0');
  });

  testWidgets('Marcar actividad actualiza repositorio y el widget', (
    tester,
  ) async {
    setDesignViewport(tester);
    final repository = DemoHomeRepository();
    await tester.pumpWidget(
      EunoraApp(dependencies: AppDependencies(homeRepository: repository)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Trabajo proyecto'));
    await tester.pumpAndSettle();
    final after = await repository.loadToday();
    expect(
      after.activities.singleWhere((a) => a.id == 'demo-proyecto').completed,
      isTrue,
    );
  });
}
