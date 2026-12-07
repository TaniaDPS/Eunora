import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/agenda/agenda.dart';
import 'package:eunora/features/goals/domain/goals_data.dart';
import 'package:eunora/shared/widgets/eunora_compact_selector.dart';
import 'package:eunora/features/agenda/pages/agenda_server_replan_page.dart';
import 'package:eunora/features/habits/pages/agregar_habito_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_agenda_p07_test.dart'
    show AgendaServer, agendaStore, agendaTestToday;
import '../../core/api_product_p06_test.dart' show serverId;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(builder: (_) => page),
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'API agenda plans an actual task and checking it updates the goal repository',
    (tester) async {
      final server = AgendaServer();
      final task = server.task(1);
      server.tasks[task['id'] as String] = task;
      server.goals[serverId(1)] = {
        'id': serverId(1),
        'client_goal_id': serverId(2),
        'completed_at': null,
        'archived_at': null,
      };
      final store = agendaStore(server);
      await store.local.write('goals', serverId(2), {
        'title': 'Mi objetivo',
        'category': 'work',
      });
      await store.local.write('tasks', task['client_task_id'] as String, {
        'title': 'Mi tarea pendiente',
      });
      await open(
        tester,
        EunoraAgendaPage(store: store, goalsRepository: store.goals),
        size: const Size(320, 640),
      );
      await tap(tester, find.byKey(const ValueKey('agenda_add')));
      await tap(tester, find.byKey(const ValueKey('agenda_select_goal')));
      await tap(tester, find.byKey(ValueKey('agenda_goal_${serverId(1)}')));
      await tap(tester, find.byKey(ValueKey('agenda_task_${serverId(1)}')));
      await tap(tester, find.text('Mi tarea pendiente').last);
      expect(
        find.text('Categoría del objetivo · Solo lectura'),
        findsOneWidget,
      );
      final work = tester.widget<EunoraCategorySelector>(
        find.byKey(const ValueKey('agenda_category_selector')),
      );
      expect(work.category, GoalCategory.work);
      expect(work.onTap, isNull);
      expect(find.byKey(const ValueKey('agenda_kind_personal')), findsNothing);
      await tap(tester, find.text('Guardar actividad'));
      expect(find.byType(EunoraAgendaEditorPage), findsNothing);
      expect(server.agenda.values.single['goal_task_id'], task['id']);
      expect(store.items.single.kind, AgendaActivityKind.work);
      await tap(tester, find.text('Sin horario'));
      final plannedId = server.agenda.keys.single;
      expect(find.textContaining('Objetivo: Mi objetivo'), findsOneWidget);
      expect(find.textContaining('America/Santiago'), findsNothing);
      await tap(tester, find.byKey(ValueKey('agenda_complete_$plannedId')));
      final goal = await store.goals.loadGoal(serverId(1));
      expect(goal!.steps.single.completed, isTrue);
      expect(goal.isCompleted, isFalse);
      await tap(tester, find.byKey(ValueKey('agenda_complete_$plannedId')));
      await tap(tester, find.byKey(ValueKey('agenda_plan_$plannedId')));
      expect(find.byType(EunoraAgendaEditorPage), findsOneWidget);
      expect(find.text('Editar actividad'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('agenda_choose_time')));
      await tap(tester, find.text('Aceptar'));
      await tap(tester, find.text('Guardar cambios'));
      expect(server.agenda, hasLength(1));
      expect(server.agenda[plannedId]!['start_time'], '09:00:00');
      expect(server.agenda[plannedId]!['goal_task_id'], task['id']);
      expect(
        server.agenda.values.where((row) => row['archived_at'] == null),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final scheduled in [true, false]) {
    testWidgets(
      'API elimina una actividad ${scheduled ? "con" : "sin"} horario tras confirmar',
      (tester) async {
        final server = AgendaServer();
        final row = server.activity(
          1,
          date: localDate(agendaTestToday()),
          start: scheduled ? '09:00:00' : null,
          end: scheduled ? '09:30:00' : null,
        );
        final id = row['id'] as String;
        server.agenda[id] = row;
        final store = agendaStore(server);
        await store.local.write(
          'agenda',
          row['client_agenda_item_id'] as String,
          {'title': 'Actividad para eliminar'},
        );
        await open(tester, EunoraAgendaPage(store: store));
        if (!scheduled) {
          await tap(tester, find.text('Sin horario'));
          await tap(tester, find.byKey(ValueKey('agenda_plan_$id')));
          final date = find.byKey(const ValueKey('agenda_plan_date'));
          final time = find.byKey(const ValueKey('agenda_choose_time'));
          await tester.ensureVisible(date);
          await tester.pumpAndSettle();
          final rowWidth = tester.getSize(time).width;
          expect(tester.getSize(date).width, greaterThan(rowWidth * 1.8));
        } else {
          final edit = find.byKey(ValueKey('agenda_edit_$id'));
          final button = tester.widget<IconButton>(edit);
          expect(button.tooltip, 'Editar actividad');
          expect((button.icon as Icon).icon, Icons.edit_outlined);
          await tap(tester, edit);
        }
        final back = tester.widget<IconButton>(
          find.byKey(const ValueKey('agenda_back')),
        );
        expect(
          ((back.icon as Image).image as AssetImage).assetName,
          'assets/icons/actions/back.png',
        );
        expect(find.text('Guardar cambios'), findsOneWidget);
        final delete = find.byKey(const ValueKey('agenda_edit_delete'));
        final icon = find.descendant(of: delete, matching: find.byType(Image));
        expect(
          (tester.widget<Image>(icon).image as AssetImage).assetName,
          'assets/icons/actions/trash.png',
        );
        await tap(tester, delete);
        await tap(tester, find.text('Cancelar'));
        expect(row['archived_at'], isNull);
        expect(find.byType(EunoraAgendaEditorPage), findsOneWidget);
        await tap(tester, delete);
        await tap(tester, find.text('Eliminar'));
        expect(row['archived_at'], isNotNull);
        expect(find.byType(EunoraAgendaEditorPage), findsNothing);
        expect(store.items.where((item) => item.id == id), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scheduled in [true, false]) {
    testWidgets(
      'Agenda abre Editar hábito para un hábito ${scheduled ? "con" : "sin"} horario',
      (tester) async {
        final server = AgendaServer();
        final row = server.habit(
          1,
          frequency: 'times_per_week',
          time: scheduled ? '10:00:00' : null,
        );
        final habitId = row['id'] as String;
        server.habits[habitId] = row;
        server.goals[serverId(1)] = {
          'id': serverId(1),
          'client_goal_id': serverId(2),
          'completed_at': null,
          'archived_at': null,
        };
        server.completions[serverId(900)] = {
          'id': serverId(900),
          'habit_id': habitId,
          'completed_on': localDate(agendaTestToday()),
          'archived_at': null,
        };
        final store = agendaStore(server);
        await store.local.write('goals', serverId(2), {
          'title': 'Mi objetivo',
          'category': 'wellbeing',
        });
        await store.local.write('habits', row['client_habit_id'] as String, {
          'title': 'Caminar',
          'category': 'Bienestar',
          'agenda_linked': true,
        });
        await open(tester, EunoraAgendaPage(store: store));
        final id = store.items.single.id;
        if (scheduled) {
          final edit = find.byKey(ValueKey('agenda_edit_$id'));
          expect(tester.widget<IconButton>(edit).tooltip, 'Editar hábito');
          await tap(tester, edit);
        } else {
          await tap(tester, find.text('Sin horario'));
          await tap(tester, find.byKey(ValueKey('agenda_flexible_icon_$id')));
          expect(find.byType(EunoraAgregarHabitoPage), findsOneWidget);
          await tap(tester, find.byKey(const ValueKey('add_habit_back')));
          expect(row['scheduled_time'], isNull);
          await tap(tester, find.byKey(ValueKey('agenda_plan_$id')));
        }
        expect(find.byType(EunoraAgregarHabitoPage), findsOneWidget);
        expect(find.text('Editar hábito'), findsOneWidget);
        expect(find.byType(EunoraAgendaEditorPage), findsNothing);
        final title = find.byKey(const ValueKey('add_habit_title'));
        expect(tester.widget<TextField>(title).controller!.text, 'Caminar');
        await tester.enterText(title, 'Caminar por el parque');
        if (!scheduled) {
          await tap(
            tester,
            find.byKey(const ValueKey('add_habit_agenda_time')),
          );
          await tap(tester, find.text('OK'));
        }
        await tap(tester, find.byKey(const ValueKey('add_habit_save')));
        expect(find.byType(EunoraAgregarHabitoPage), findsNothing);
        expect(server.habits.keys, [habitId]);
        expect(server.agenda, isEmpty);
        expect(row['frequency_type'], 'times_per_week');
        expect(row['times_per_week'], 3);
        expect(row['goal_id'], serverId(1));
        expect(row['scheduled_time'], isNotNull);
        expect(server.completions, hasLength(1));
        expect(store.items.single.completed, isTrue);
        expect(store.items.single.habitId, habitId);
        expect(find.text('Caminar por el parque'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'failed activity save keeps the form and same draft for an explicit retry',
    (tester) async {
      final server = AgendaServer()..loseCreation = true;
      final store = agendaStore(server);
      await open(
        tester,
        EunoraAgendaPage(store: store, goalsRepository: store.goals),
      );
      await tap(tester, find.byKey(const ValueKey('agenda_add')));
      await tester.enterText(
        find.byKey(const ValueKey('agenda_activity_title')),
        'Actividad real',
      );
      await tap(tester, find.text('Guardar actividad'));
      expect(find.byType(EunoraAgendaEditorPage), findsOneWidget);
      expect(server.agenda, hasLength(1));
      await tap(tester, find.text('Guardar actividad'));
      expect(find.byType(EunoraAgendaEditorPage), findsNothing);
      expect(server.agenda, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'API day load failure is visible and can be retried; date navigation loads projections',
    (tester) async {
      final server = AgendaServer()..rejectDay = 503;
      final habit = server.habit(1);
      server.habits[habit['id'] as String] = habit;
      final store = agendaStore(server);
      await store.local.write('habits', habit['client_habit_id'] as String, {
        'title': 'Caminar',
      });
      await open(tester, EunoraAgendaPage(store: store));
      expect(
        find.text('No pudimos cargar este día. Reintentar'),
        findsOneWidget,
      );
      server.rejectDay = null;
      await tap(tester, find.text('No pudimos cargar este día. Reintentar'));
      await tap(tester, find.byKey(const ValueKey('agenda_day_Ayer')));
      await tap(tester, find.text('Sin horario'));
      expect(find.text('Caminar'), findsOneWidget);
      final yesterday = DateTime(
        agendaTestToday().year,
        agendaTestToday().month,
        agendaTestToday().day - 1,
      );
      final id = store.items.single.id;
      await tap(tester, find.byKey(ValueKey('agenda_complete_$id')));
      expect(
        server.completions.values.single['completed_on'],
        localDate(yesterday),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'replanning reviews real movements, then recovers a lost apply response after reopening',
    (tester) async {
      final server = AgendaServer();
      final row = server.activity(1);
      server.agenda[row['id'] as String] = row;
      var store = agendaStore(server);
      await store.local.write(
        'agenda',
        row['client_agenda_item_id'] as String,
        {'title': 'Actividad elegida'},
      );
      await open(
        tester,
        EunoraAgendaServerReplanPage(store: store, day: DateTime(2030, 1, 2)),
      );
      await tap(tester, find.byKey(ValueKey('replan_move_${row['id']}')));
      await tap(tester, find.byKey(const ValueKey('replan_preview')));
      expect(server.applications, 0);
      expect(
        find.textContaining('09:00:00–09:30:00 → 11:00:00–11:30:00'),
        findsOneWidget,
      );
      expect(find.text('Trabajo proyecto'), findsNothing);
      server.loseApplication = true;
      await tap(tester, find.byKey(const ValueKey('replan_apply')));
      expect(server.applications, 1);
      expect(find.text('Recuperar aplicación'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      store = agendaStore(server);
      await open(
        tester,
        EunoraAgendaServerReplanPage(store: store, day: DateTime(2030, 1, 2)),
      );
      expect(find.text('Recuperar aplicación'), findsOneWidget);
      server.stale = true;
      await tap(tester, find.byKey(const ValueKey('replan_apply')));
      expect(server.applications, 1);
      expect(await store.pendingApplication(), isEmpty);
      expect(find.byType(EunoraAgendaServerReplanPage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a stale proposal is not shown as applied and requires another selection and preview',
    (tester) async {
      final server = AgendaServer()..stale = true;
      final row = server.activity(1);
      server.agenda[row['id'] as String] = row;
      final store = agendaStore(server);
      await open(
        tester,
        EunoraAgendaServerReplanPage(store: store, day: DateTime(2030, 1, 2)),
      );
      await tap(tester, find.byKey(ValueKey('replan_move_${row['id']}')));
      await tap(tester, find.byKey(const ValueKey('replan_preview')));
      await tap(tester, find.byKey(const ValueKey('replan_apply')));
      expect(
        find.textContaining('La propuesta venció o cambió la agenda.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('replan_apply')), findsNothing);
      expect(server.applications, 0);
      expect(row['start_time'], '09:00:00');
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(320, 640), const Size(412, 915)]) {
    testWidgets('server planning controls and real preview fit $size', (
      tester,
    ) async {
      final server = AgendaServer();
      final row = server.activity(1);
      server.agenda[row['id'] as String] = row;
      final store = agendaStore(server);
      await open(
        tester,
        EunoraAgendaServerReplanPage(store: store, day: DateTime(2030, 1, 2)),
        size: size,
      );
      await tap(tester, find.byKey(ValueKey('replan_move_${row['id']}')));
      await tap(tester, find.byKey(const ValueKey('replan_preview')));
      await tester.ensureVisible(find.byKey(const ValueKey('replan_apply')));
      expect(tester.takeException(), isNull);
    });
  }
}
