import 'dart:convert';

import 'package:eunora/core/api/api_agenda_store.dart';
import 'package:eunora/core/calendar_zone.dart';
import 'package:eunora/core/config/app_config.dart';
import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/agenda/agenda.dart';
import 'package:eunora/features/focus/presentation/focus_labels.dart';
import 'package:eunora/features/focus/data/home_backed_focus_repository.dart';
import 'package:eunora/features/home/domain/home_dashboard.dart';
import 'package:eunora/features/home/pages/home_page.dart';
import 'package:eunora/features/home/presentation/home_formatters.dart';
import 'package:eunora/features/habits/domain/habit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_agenda_p07_test.dart'
    show AgendaServer, agendaStore, agendaTestNow;
import '../../core/api_client_test.dart' show MemoryCredentials;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ApiHomeRepository homeFor(ApiAgendaStore store) => ApiHomeRepository(
    store.api,
    store.local,
    ApiIntentionRepository(store.api, store.local),
    agendaStore: store,
  );

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(finder));
    await tester.pumpAndSettle();
  }

  test('Home reuses day projections, preserves work, dates and habit completion without duplicates', () async {
    final server = AgendaServer();
    final today = localDate(
      CalendarZone.dateAt(agendaTestNow(), AppConfig.timeZone),
    );
    final row = server.activity(1, date: today);
    server.agenda[row['id'] as String] = row;
    final future = server.activity(2, date: '2040-01-02');
    server.agenda[future['id'] as String] = future;
    final habit = server.habit(1);
    server.habits[habit['id'] as String] = habit;
    final store = agendaStore(server);
    await store.local.write('agenda', row['client_agenda_item_id'] as String, {
      'title': 'Preparar informe',
      'kind': 'work',
    });
    await store.local.write('habits', habit['client_habit_id'] as String, {
      'title': 'Caminar',
    });
    final home = homeFor(store);
    final dashboard = await home.loadToday();
    expect(dashboard.activities, hasLength(2));
    expect(dashboard.activities.map((a) => a.id).toSet(), hasLength(2));
    expect(dashboard.activities.any((a) => a.id == future['id']), isFalse);
    final work = dashboard.activities.firstWhere((a) => a.id == row['id']);
    expect(work.category, AgendaCategory.work);
    expect(HomeFormatters.category(work.category), 'Trabajo');
    expect(FocusLabels.category(work.category), 'Trabajo');
    final projected = dashboard.activities.firstWhere(
      (a) => a.id.startsWith('habit:'),
    );
    expect(projected.id, 'habit:${habit['id']}:$today');
    expect(projected.hasFixedTime, isFalse);
    expect(projected.isAgendaItem, isFalse);
    final focus = await HomeBackedFocusRepository(homeRepository: home)
        .loadOverview();
    expect(focus.eligibleActivities.single.id, work.id);
    expect(projected.startsAt.day, store.calendarToday.day);
    await home.setActivityCompleted(activityId: projected.id, completed: true);
    await home.setActivityCompleted(activityId: projected.id, completed: true);
    expect(server.completions, hasLength(1));
    expect(server.completions.values.single['completed_on'], today);
    expect(
      (await home.loadToday()).activities
          .firstWhere((a) => a.id == projected.id)
          .completed,
      isTrue,
    );
    await home.setActivityCompleted(activityId: projected.id, completed: false);
    expect(server.completions, isEmpty);
    expect(
      (await home.loadToday()).activities
          .firstWhere((a) => a.id == projected.id)
          .completed,
      isFalse,
    );
  });

  for (final withStore in [false, true]) {
    testWidgets(
      'Home and Agenda show the same habit and refresh completion (store: $withStore)',
      (tester) async {
        viewport(tester);
        final server = AgendaServer();
        final habit = server.habit(1, time: '09:00');
        server.habits[habit['id'] as String] = habit;
        final store = agendaStore(server);
        await store.local.write('habits', habit['client_habit_id'] as String, {
          'title': 'Caminar',
        });
        final home = homeFor(store);
        final id =
            'habit:${habit['id']}:${localDate(CalendarZone.dateAt(agendaTestNow(), AppConfig.timeZone))}';
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => EunoraHomePage(
                repository: home,
                agendaStore: withStore ? store : null,
                onOpenAgenda: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => EunoraAgendaPage(store: store),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Caminar'), findsOneWidget);
        await tap(tester, find.byKey(ValueKey('home_activity_$id')));
        expect(server.completions, hasLength(1));
        await tap(tester, find.text('Ver todo'));
        expect(find.text('Caminar'), findsOneWidget);
        await tap(tester, find.text('Sin horario'));
        expect(find.text('Caminar'), findsNothing);
        await tap(tester, find.text('Agenda'));
        expect(find.text('Caminar'), findsOneWidget);
        expect(store.items.single.completed, isTrue);
        await tap(tester, find.byKey(ValueKey('agenda_toggle_$id')));
        await tap(tester, find.byKey(const ValueKey('agenda_back')));
        expect(find.text('Caminar'), findsOneWidget);
        expect(server.completions, isEmpty);
        final row = find.byKey(ValueKey('home_activity_$id'));
        expect(
          find.descendant(of: row, matching: find.byIcon(Icons.check)),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('Home refreshes created and edited API habits while preserving IDs and dates', () async {
    final server = AgendaServer();
    final store = agendaStore(server);
    final home = homeFor(store);
    expect((await home.loadToday()).activities, isEmpty);
    Habit draft(String id, String title, {String? time}) => Habit(
      id: id,
      title: title,
      category: 'Bienestar',
      frequency: HabitFrequency.daily,
      targetPerWeek: 7,
      agendaLinked: true,
      scheduledTime: time,
    );
    await store.habits.saveHabit(draft('new-habit', 'Pausa diaria'));
    final created = (await home.loadToday()).activities.single;
    final habitId = server.habits.keys.single;
    expect(created.title, 'Pausa diaria');
    await store.habits.saveHabit(
      draft(habitId, 'Pausa y respiración', time: '11:00'),
    );
    final edited = (await home.loadToday()).activities.single;
    expect(edited.id, created.id);
    expect(edited.title, 'Pausa y respiración');
    expect(edited.startsAt.hour, 11);
    expect(localDate(edited.startsAt), localDate(created.startsAt));
    expect(server.habits, hasLength(1));
  });

  for (final source in [
    'local',
    'long',
    'preset',
    'missing',
    'unavailable',
    'none',
  ]) {
    testWidgets('Home intention state from API: $source', (tester) async {
      viewport(tester);
      final server = AgendaServer();
      final transport = ApiTransport(
        baseUrl: 'https://intentions.test/api/v1',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/guiding-intentions/current')) {
            return source == 'none'
                ? server.response({}, 404)
                : server.response({
                    'id': 'active-intention',
                    'client_guiding_intention_id': 'client-intention',
                    'area': 'organization_goals',
                    'statement_kind':
                        source == 'preset' || source == 'unavailable'
                        ? 'preset'
                        : 'custom_local',
                    'statement_key': 'demo.intention.constancy',
                  });
          }
          if (request.url.path.endsWith('/catalog/labels')) {
            return source == 'unavailable'
                ? server.response({}, 503)
                : server.response({
                    'demo.intention.constancy': {
                      'title': 'Mantener constancia en mis proyectos sin sobrecargarme',
                    },
                  });
          }
          return server.send(request);
        }),
      );
      final credentials = MemoryCredentials()
        ..value = jsonEncode({
          'token': newSessionToken(),
          'profile_id': 'owner',
        });
      final api = ApiClient(
        transport,
        AnonymousSessions(transport, credentials),
      );
      final local = LocalContent(api);
      const longTitle =
          'Cuidar mi tiempo y avanzar paso a paso hacia mis '
          'objetivos, respetando mis momentos de descanso y bienestar cada día';
      if (source == 'local' || source == 'long') {
        await local.write('intentions', 'client-intention', {
          'title': source == 'long' ? longTitle : 'Mi intención privada',
        });
      }
      final store = ApiAgendaStore(api, local);
      final home = homeFor(store);
      final dashboard = await home.loadToday();
      expect(dashboard.currentIntention == null, source == 'none');
      await tester.pumpWidget(
        MaterialApp(home: EunoraHomePage(repository: home)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Intención sin texto local'), findsNothing);
      expect(find.text('demo.intention.constancy'), findsNothing);
      expect(find.text('active-intention'), findsNothing);
      expect(
        find.text(switch (source) {
          'local' => 'Mi intención privada',
          'long' => longTitle,
          'preset' => 'Mantener constancia en mis proyectos sin sobrecargarme',
          'none' => 'Aún no tienes una intención',
          _ => 'Texto de intención no disponible',
        }),
        findsOneWidget,
      );
      final titleFinder = find.byKey(const ValueKey('home_intention_title'));
      final title = tester.widget<Text>(titleFinder);
      expect(title.maxLines, isNull);
      final paragraph = tester.renderObject<RenderParagraph>(titleFinder);
      expect(paragraph.didExceedMaxLines, isFalse);
      final card = tester.getRect(
        find.byKey(const ValueKey('home_current_intention')),
      );
      expect(
        card.bottom,
        lessThan(
          tester.getTopLeft(find.text('Menos prisa.\nMás intención.')).dy,
        ),
      );
      expect(tester.getRect(titleFinder).bottom, lessThan(card.bottom));
      if (source == 'long') {
        expect(paragraph.size.height, greaterThan(32));
        expect(card.height, greaterThan(96 * 320 / 360));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'resuming Home preserves the selected Agenda day and visible activities',
    (tester) async {
      viewport(tester);
      final today = CalendarZone.dateAt(agendaTestNow(), AppConfig.timeZone);
      final tomorrow = today.add(const Duration(days: 1));
      final server = AgendaServer();
      final current = server.activity(1, date: localDate(today));
      final selected = server.activity(2, date: localDate(tomorrow));
      server.agenda[current['id'] as String] = current;
      server.agenda[selected['id'] as String] = selected;
      final store = agendaStore(server);
      await store.local.write(
        'agenda',
        current['client_agenda_item_id'] as String,
        {'title': 'Actividad de hoy'},
      );
      await store.local.write(
        'agenda',
        selected['client_agenda_item_id'] as String,
        {'title': 'Actividad de mañana'},
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => EunoraHomePage(
              repository: homeFor(store),
              onOpenAgenda: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => EunoraAgendaPage(store: store),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Ver todo'));
      await tap(tester, find.byKey(const ValueKey('agenda_day_Mañana')));
      expect(find.text('Actividad de mañana'), findsOneWidget);
      final totals = Map<String, int>.of(store.totals);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.text('Actividad de mañana'), findsOneWidget);
      expect(find.text('Actividad de hoy'), findsNothing);
      expect(store.items.single.scheduledDate, tomorrow);
      expect(store.totals, totals);
      await store.load();
      expect(
        server.agendaRequests.last.url.queryParameters['date'],
        localDate(tomorrow),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
