import 'live_target.dart';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/api_analytics.dart';
import 'package:eunora/core/api/api_agenda_store.dart';
import 'package:eunora/core/api/api_focus_sessions.dart';
import 'package:eunora/core/api/api_repositories.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/wellbeing/data/mood_energy_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client_test.dart' show MemoryCredentials;

void main() {
  test('seeded account loads real home, analytics, habits, goals and agenda without local labels', () async {
    SharedPreferences.setMockInitialValues({});
    final transport = ApiTransport(baseUrl: await verifiedLiveTarget());
    addTearDown(transport.client.close);
    final api = ApiClient(
      transport,
      AnonymousSessions(transport, MemoryCredentials()),
    );
    final local = LocalContent(api);
    final intentions = ApiIntentionRepository(api, local);
    final goalRepository = ApiGoalsRepository(api, local);
    final habitRepository = ApiHabitRepository(api, local);
    final focus = ApiFocusSessions(
      api,
      local,
      goalRepository,
      InMemoryFocusTaskCompletionStore(),
    );
    final agenda = ApiAgendaStore(
      api,
      local,
      goals: goalRepository,
      habits: habitRepository,
    );
    final homeRepository = ApiHomeRepository(
      api,
      local,
      intentions,
      focusSessions: focus,
      agendaStore: agenda,
    );
    final mood = MoodEnergyStore(api: api);
    final analytics = ApiAnalyticsRepository(api, mood);
    await api.sessions.loginAccount(
      const String.fromEnvironment(
        'DEMO_ACCOUNT_EMAIL',
        defaultValue: 'demo@eunora.app',
      ),
      const String.fromEnvironment('DEMO_ACCOUNT_PASSWORD'),
    );
    addTearDown(() async {
      await api.sessions.logoutAccount();
    });
    final home = await homeRepository.loadToday();
    expect(
      home.currentIntention!.title,
      'Mantener constancia en mis proyectos sin sobrecargarme',
    );
    expect(home.activities, isNotEmpty);
    expect(
      home.activities.any((a) => a.title.contains('sin texto local')),
      isFalse,
    );
    final goals = await goalRepository.loadGoals();
    expect(goals.length, 2);
    expect(goals.any((g) => g.title.contains('constancia')), isTrue);
    final habits = await habitRepository.loadHabits();
    expect(habits.length, 3);
    expect(habits.any((h) => h.title == 'Lectura técnica'), isTrue);
    expect(habits.every((h) => h.completedDates.length >= 13), isTrue);
    await agenda.load();
    expect(agenda.items, isNotEmpty);
    expect(
      agenda.items.any((a) => a.title.contains('sin texto local')),
      isFalse,
    );
    final report = await analytics.loadReport(period: 'last_31_days');
    expect(report.period['focus_effective_seconds'], greaterThan(0));
    expect(report.period['usage_seconds'], greaterThan(0));
    expect(report.period['habits_completed'], greaterThan(0));
    expect(
      report.daily
          .where((d) => (d['focus_effective_seconds'] as int? ?? 0) > 0)
          .length,
      greaterThanOrEqualTo(13),
    );
    await mood.refreshHistory();
    expect(mood.entries.length, greaterThanOrEqualTo(7));
  }, skip: !const bool.fromEnvironment('EUNORA_DEMO_LIVE_API'));
}
