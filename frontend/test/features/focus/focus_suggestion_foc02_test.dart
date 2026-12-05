import 'dart:async';

import 'package:eunora/features/focus/data/demo/demo_focus_preparation_repository.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/focus/domain/focus_overview.dart';
import 'package:eunora/features/focus/domain/focus_repository.dart';
import 'package:eunora/features/focus/pages/focus_page.dart';
import 'package:eunora/features/focus/pages/prepare_focus_page.dart';
import 'package:eunora/features/goals/data/shared_goals_repository.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements FocusRepository {
  _Repository(this.load);
  Future<FocusOverview> Function() load;

  @override
  Future<FocusOverview> loadOverview() => load();
}

final activity = AgendaActivity(
  id: 'agenda-real',
  startsAt: DateTime(2026, 12, 4, 13, 20),
  title: 'Leer un libro',
  category: AgendaCategory.personal,
  completed: false,
);

void main() {
  Future<void> open(WidgetTester tester, _Repository repository) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final goals = SharedGoalsRepository(
      taskCompletionStore: InMemoryFocusTaskCompletionStore(),
    );
    addTearDown(goals.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraFocusPage(
          repository: repository,
          goalsRepository: goals,
          preparationRepository: EmptyFocusPreparationRepository(),
          onTabSelected: (_) {},
          onGoHome: () {},
        ),
      ),
    );
    await tester.pump();
  }

  test('Una sugerencia nunca utiliza un elemento completado', () {
    final done = activity.copyWith(completed: true);
    expect(FocusOverview(eligibleActivities: [done]).suggestedActivity, isNull);
    expect(
      FocusOverview(eligibleActivities: [done, activity]).suggestedActivity,
      same(activity),
    );
  });

  testWidgets('Carga visible, sugerencia real y preparación de la actividad', (
    tester,
  ) async {
    final pending = Completer<FocusOverview>();
    await open(tester, _Repository(() => pending.future));
    expect(find.text('Buscando una sugerencia…'), findsOneWidget);
    expect(find.text('Sugerido para ahora'), findsNothing);
    expect(find.text('Iniciar un enfoque libre'), findsOneWidget);
    pending.complete(FocusOverview(eligibleActivities: [activity]));
    await tester.pumpAndSettle();
    expect(find.text('Sugerido para ahora'), findsOneWidget);
    expect(find.text('Leer un libro'), findsOneWidget);
    expect(find.textContaining('13:20'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('focus_suggestion_action')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EunoraPrepareFocusPage>(find.byType(EunoraPrepareFocusPage))
          .selectedActivity
          ?.id,
      activity.id,
    );
  });

  testWidgets('Agenda vacía mantiene enfoque libre y selector', (tester) async {
    await open(
      tester,
      _Repository(() async => FocusOverview(eligibleActivities: [])),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sugerido para ahora'), findsNothing);
    expect(find.textContaining('sin presiones'), findsOneWidget);
    expect(find.text('Elegir otro objetivo o actividad'), findsOneWidget);
    expect(find.text('Iniciar un enfoque libre'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('focus_suggestion_action')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EunoraPrepareFocusPage>(find.byType(EunoraPrepareFocusPage))
          .selectedActivity,
      isNull,
    );
  });

  testWidgets('Error permite reintentar sin ocultar el enfoque libre', (
    tester,
  ) async {
    final repo = _Repository(() async => throw StateError('offline'));
    await open(tester, repo);
    await tester.pumpAndSettle();
    expect(find.text('No pudimos cargar las sugerencias.'), findsOneWidget);
    expect(find.text('Sugerido para ahora'), findsNothing);
    expect(find.text('Iniciar un enfoque libre'), findsOneWidget);
    repo.load = () async => FocusOverview(eligibleActivities: [activity]);
    await tester.tap(find.byKey(const ValueKey('focus_retry_suggestions')));
    await tester.pumpAndSettle();
    expect(find.text('Leer un libro'), findsOneWidget);
    expect(find.text('No pudimos cargar las sugerencias.'), findsNothing);
  });

  testWidgets('Error de consulta no bloquea preparar enfoque libre', (
    tester,
  ) async {
    await open(tester, _Repository(() async => throw StateError('offline')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('focus_suggestion_action')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EunoraPrepareFocusPage>(find.byType(EunoraPrepareFocusPage))
          .selectedActivity,
      isNull,
    );
  });

  testWidgets('Una selección manual se distingue de una sugerencia', (
    tester,
  ) async {
    final second = AgendaActivity(
      id: 'agenda-otra',
      startsAt: DateTime(2026, 12, 4, 15),
      title: 'Otra actividad real',
      category: AgendaCategory.work,
      completed: false,
    );
    await open(
      tester,
      _Repository(
        () async => FocusOverview(eligibleActivities: [activity, second]),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getCenter(find.text('Elegir otro objetivo o actividad')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Otra actividad real'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('focus_picker_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Actividad elegida'), findsOneWidget);
    expect(find.text('Sugerido para ahora'), findsNothing);
    expect(find.text('Otra actividad real'), findsOneWidget);
  });
}
