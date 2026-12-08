import 'dart:async';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/app/eunora_shell.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';

import 'package:eunora/core/api/api_client.dart' show Json;
import 'package:eunora/core/api/api_focus_sessions.dart';
import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/config/app_config.dart';
import 'package:eunora/features/intentions/data/in_memory_intention_repository.dart';
import 'package:eunora/features/intentions/domain/intention_repository.dart';
import 'package:eunora/features/intentions/pages/mi_intencion_page.dart';
import 'package:eunora/features/onboarding/pages/onboarding_accompaniment_page.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/core/privacy/profile_privacy.dart';
import 'package:eunora/core/reminders/local_reminders.dart';
import 'package:eunora/core/usage/usage_capture_controller.dart';
import 'package:eunora/features/auth/auth.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/goals/data/shared_goals_repository.dart';
import 'package:eunora/features/profile/pages/api_settings_page.dart';
import 'package:eunora/features/profile/pages/profile_data_page.dart';
import 'package:eunora/features/profile/profile.dart';
import 'package:eunora/shared/widgets/eunora_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_settings_test.dart' show SettingsServer;
import '../../core/local_reminders_p15_test.dart'
    show RecordingReminders, ReminderServer;
import '../../core/usage_capture_test.dart' show UsagePlatform;

class _DefenseRecordingReminders extends RecordingReminders {
  final demos = <Json>[];

  @override
  Future<Json> invoke(String method, [Json? arguments]) async {
    if (method == 'defenseIntervention') {
      demos.add(arguments!);
      return {'posted': permission == 'granted'};
    }
    return super.invoke(method, arguments);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  LocalReminders remindersFor(
    SettingsServer server,
    RecordingReminders native,
  ) {
    final tasks = InMemoryFocusTaskCompletionStore();
    return LocalReminders(
      server.api,
      ApiFocusSessions(
        server.api,
        LocalContent(server.api),
        SharedGoalsRepository(taskCompletionStore: tasks),
        tasks,
      ),
      platform: native,
      focusNotice: (method, [arguments]) async => {'supported': false},
    );
  }

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    double width = 360,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder row(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(Row)).first;
  Switch toggle(WidgetTester tester, String title) => tester.widget<Switch>(
    find.descendant(of: row(title), matching: find.byType(Switch)),
  );

  testWidgets(
    'API Profile opens dedicated botanical pages without simulated permissions',
    (tester) async {
      final server = SettingsServer();
      final native = RecordingReminders();
      final reminders = remindersFor(server, native);
      addTearDown(reminders.dispose);
      final usage = UsageCaptureController(
        settings: server.settings,
        focus: reminders.focus,
        platform: UsagePlatform(),
      );
      addTearDown(usage.dispose);
      await open(
        tester,
        EunoraProfilePage(
          api: server.api,
          reminders: reminders,
          usageCapture: usage,
          privacy: ProfilePrivacy(server.api),
          userStore: EunoraUserStore(persist: false),
          onTabSelected: (_) {},
        ),
      );
      expect(find.text('Recordatorios de foco'), findsNothing);
      for (final entry in <String, Type>{
        'Permisos': EunoraPrivacyPage,
        'Notificaciones': EunoraNotificationsPage,
        'Intervenciones y sugerencias': EunoraInterventionsPage,
      }.entries) {
        await tap(tester, find.text(entry.key));
        expect(find.byType(entry.value), findsOneWidget);
        expect(find.byType(EunoraApiSettingsPage), findsNothing);
        expect(find.byType(EunoraProfileSubpage), findsOneWidget);
        expect(find.byType(EunoraBottomNav), findsOneWidget);
        expect(find.textContaining('simulad'), findsNothing);
        expect(server.writes, isEmpty);
        expect(tester.takeException(), isNull);
        await tap(tester, find.byKey(const Key('profile-back')));
      }
    },
  );

  testWidgets(
    'requested suggestion uses the API without changing the selected intention or preferences',
    (tester) async {
      final server = SettingsServer();
      await server.api.sessions.connect();
      final native = RecordingReminders();
      final reminders = remindersFor(server, native);
      addTearDown(reminders.dispose);
      await open(
        tester,
        EunoraNotificationsPage(
          settings: server.settings,
          reminders: reminders,
        ),
      );
      const preview = Key('test-intervention-notification');
      expect(find.byKey(preview), findsNothing);
      final repository = InMemoryIntentionRepository(
        const IntentionSelection(
          categoryId: 'redes',
          title: 'Usar las redes con más conciencia',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraShell(
            dependencies: AppDependencies(
              homeRepository: DemoHomeRepository(),
              intentionRepository: repository,
              api: server.api,
              reminders: reminders,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('home_current_intention')));
      expect(find.byType(EunoraMiIntencionPage), findsOneWidget);
      final intentionPage = tester.widget<EunoraMiIntencionPage>(
        find.byType(EunoraMiIntencionPage),
      );
      expect(intentionPage.onDefenseDemo != null, AppConfig.defenseMode);
      expect(
        find.byKey(const Key('defense-demo-notification')),
        AppConfig.defenseMode ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(preview),
        AppConfig.defenseMode ? findsNothing : findsOneWidget,
      );
      if (AppConfig.defenseMode) {
        expect(server.requestedInterventions, isEmpty);
      } else {
        await tap(tester, find.byKey(preview));
        expect(
          server.requestedInterventions.single['statement_key'],
          'eunora.social_media.mindful_use.v1',
        );
        await tap(tester, find.byKey(const ValueKey('intention-sleep')));
        await tap(tester, find.byKey(const ValueKey('onboarding-statement-1')));
        await tap(tester, find.byKey(preview));
        expect(
          server.requestedInterventions.last['statement_key'],
          'eunora.rest.recover_energy.v1',
        );
        expect(server.requestedInterventions, hasLength(2));
      }
      expect(native.previewKeys, isEmpty);
      expect((await repository.loadSelection())?.categoryId, 'redes');
      expect(server.writes, isEmpty);
      // Dispose the previous Navigator, including the pushed intention route.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraInterventionsPage(
            settings: server.settings,
            reminders: reminders,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Cambiar'));
      expect(find.byType(EunoraMiIntencionPage), findsOneWidget);
      expect(find.byKey(preview), findsNothing);
      expect(find.byKey(const Key('defense-demo-notification')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        const MaterialApp(home: EunoraOnboardingAccompanimentPage()),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(preview), findsNothing);
      expect(find.byKey(const Key('defense-demo-notification')), findsNothing);
    },
  );

  testWidgets('explicit defense notice uses native permission result only', (
    tester,
  ) async {
    final server = SettingsServer();
    await server.api.sessions.connect();
    final native = _DefenseRecordingReminders()..permission = 'denied';
    final reminders = remindersFor(server, native);
    addTearDown(reminders.dispose);
    final repository = InMemoryIntentionRepository(
      const IntentionSelection(
        categoryId: 'redes',
        title: 'Usar las redes con más conciencia',
      ),
    );
    await open(
      tester,
      EunoraShell(
        dependencies: AppDependencies(
          homeRepository: DemoHomeRepository(),
          intentionRepository: repository,
          api: server.api,
          reminders: reminders,
        ),
      ),
    );
    await tap(tester, find.byKey(const ValueKey('home_current_intention')));
    final demo = find.byKey(const Key('defense-demo-notification'));
    expect(demo, AppConfig.defenseMode ? findsOneWidget : findsNothing);
    expect(
      find.byKey(const Key('test-intervention-notification')),
      AppConfig.defenseMode ? findsNothing : findsOneWidget,
    );
    if (AppConfig.defenseMode) {
      await tap(tester, demo);
      expect(native.demos, hasLength(1));
      expect(
        find.textContaining('No pudimos mostrar la notificación'),
        findsOneWidget,
      );
      expect(find.byType(EunoraMiIntencionPage), findsOneWidget);
      native.permission = 'granted';
      // Let the blocked-notice message expire before testing the next request.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, demo);
      expect(native.demos, hasLength(2));
      expect(
        native.demos.last['notification_copy'],
        'eunora.social_media.mindful_use.v1',
      );
      expect(native.demos.last['id'], isNot(native.demos.first['id']));
      expect(find.byType(EunoraMiIntencionPage), findsOneWidget);
    }
    expect(server.requestedInterventions, isEmpty);
    expect(server.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('interventions can enable phone delivery for existing accounts', (
    tester,
  ) async {
    final server = SettingsServer();
    await server.api.sessions.connect();
    final native = RecordingReminders();
    final reminders = remindersFor(server, native);
    addTearDown(reminders.dispose);
    await open(
      tester,
      EunoraNotificationsPage(settings: server.settings, reminders: reminders),
    );
    const title = 'Intervenciones en el teléfono';
    final control = find.descendant(
      of: row(title),
      matching: find.byType(Switch),
    );
    expect(toggle(tester, title).value, isFalse);
    await tap(tester, control);
    expect(server.preferences['notifications_enabled'], isTrue);
    expect(toggle(tester, title).value, isTrue);
    await tap(tester, control);
    expect(toggle(tester, title).value, isFalse);
    final saved = await LocalContent(server.api).read('reminders', 'settings');
    expect(saved['interventions'], isFalse);
    expect(saved['postponed'], isFalse);
    expect(
      server.preferences['notifications_enabled'],
      isTrue,
      reason: 'Other reminder categories must remain enabled.',
    );
  });

  testWidgets(
    'notifications keep category choices and delegate Android access to Permissions',
    (tester) async {
      final server = SettingsServer();
      await server.api.sessions.connect();
      final native = RecordingReminders()..permission = 'denied';
      final reminders = remindersFor(server, native);
      addTearDown(reminders.dispose);
      var openedPermissions = 0;
      Widget page() => EunoraNotificationsPage(
        key: UniqueKey(),
        settings: server.settings,
        reminders: reminders,
        onOpenPermissions: () async {
          openedPermissions++;
          native.permission = 'granted';
        },
      );
      Future<void> flip(String title) => tap(
        tester,
        find.descendant(of: row(title), matching: find.byType(Switch)),
      );
      await open(tester, page());
      expect(find.text('No concedido'), findsOneWidget);
      expect(find.textContaining('Tus horarios se conservan'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(5));
      expect(find.text('Resumen semanal'), findsNothing);
      expect(find.text('Avisos de la sesión'), findsNothing);
      await tap(tester, find.text('Agenda'));
      expect(
        find.byKey(const ValueKey('eunora_selection_page')),
        findsOneWidget,
      );
      expect(find.byType(BottomSheet), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('eunora_selection_page')), findsNothing);
      expect(server.writes, isEmpty);
      await tap(tester, find.text('Configurar ›'));
      expect(openedPermissions, 1);
      expect(find.text('Concedido'), findsOneWidget);
      expect(native.calls.where((c) => c == 'requestPermission'), isEmpty);
      expect(server.writes, isEmpty);
      await flip('Agenda');
      await flip('Hábitos');
      await flip('Objetivos');
      await flip('Horario sin sugerencias');
      final saved = await LocalContent(server.api)
          .read('reminders', 'settings');
      expect(saved['agenda'], isFalse);
      expect(saved['habits'], isFalse);
      final daily = saved['daily_reminder_draft'] as Map;
      expect(daily['habits_enabled'], isTrue);
      expect(daily['goals_enabled'], isTrue);
      expect(daily['habits_time'], '20:00');
      expect(daily['goals_time'], '19:00');
      expect(server.preferences['notifications_enabled'], isTrue);
      expect(server.preferences['quiet_start'], isNull);
      expect(server.preferences['quiet_end'], isNull);
      await tester.pumpWidget(MaterialApp(home: page()));
      await tester.pumpAndSettle();
      expect(toggle(tester, 'Agenda').value, isFalse);
      expect(toggle(tester, 'Hábitos').value, isTrue);
      expect(toggle(tester, 'Objetivos').value, isTrue);
      expect(toggle(tester, 'Horario sin sugerencias').value, isFalse);
      expect(
        server.writes.every((body) => !body.containsKey('weekly_summary')),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'denied Android permission preserves chosen reminders but never schedules alarms',
    (tester) async {
      final h = ReminderServer();
      h.native.permission = 'denied';
      addTearDown(h.controller.dispose);
      await h.start();
      try {
        await open(
          tester,
          EunoraNotificationsPage(
            settings: ApiSettings(h.api),
            reminders: h.controller,
          ),
        );
        expect(find.text('No concedido'), findsOneWidget);
        await tap(
          tester,
          find.descendant(of: row('Hábitos'), matching: find.byType(Switch)),
        );
        expect(toggle(tester, 'Hábitos').value, isTrue);
        final saved = await LocalContent(h.api).read('reminders', 'settings');
        expect(
          (saved['daily_reminder_draft'] as Map)['habits_enabled'],
          isTrue,
        );
        expect(h.native.current, isNull);
        expect(h.native.snapshots, isEmpty);
        expect(h.native.permission, 'denied');
        expect(h.native.calls.where((c) => c == 'requestPermission'), isEmpty);
        expect(
          find.textContaining('Tus horarios se conservan'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        h.controller.detach();
      }
    },
  );

  testWidgets(
    'failed preference write keeps daily reminders unchanged and permits retry',
    (tester) async {
      final server = SettingsServer()..failPreferences = true;
      await server.api.sessions.connect();
      final reminders = remindersFor(server, RecordingReminders());
      addTearDown(reminders.dispose);
      await open(
        tester,
        EunoraNotificationsPage(
          settings: server.settings,
          reminders: reminders,
        ),
      );
      Future<void> flip() => tap(
        tester,
        find.descendant(of: row('Hábitos'), matching: find.byType(Switch)),
      );
      await flip();
      expect(toggle(tester, 'Hábitos').value, isFalse);
      expect(server.preferences['notifications_enabled'], isFalse);
      expect(
        (await LocalContent(server.api)
            .read('reminders', 'settings'))['daily_reminder_draft'],
        isNull,
      );
      expect(
        find.textContaining('No pudimos confirmar el cambio'),
        findsOneWidget,
      );
      server.failPreferences = false;
      await tap(tester, find.text('Reintentar'));
      await flip();
      expect(server.preferences['notifications_enabled'], isTrue);
      expect(toggle(tester, 'Hábitos').value, isTrue);
      final saved = await LocalContent(server.api)
          .read('reminders', 'settings');
      expect((saved['daily_reminder_draft'] as Map)['habits_enabled'], isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  for (final status in [401, 403, 503]) {
    testWidgets(
      'API read $status never leaves simulated intervention controls active',
      (tester) async {
        final server = SettingsServer()..preferencesReadStatus = status;
        await open(tester, EunoraInterventionsPage(settings: server.settings));
        for (final element in tester.widgetList<Switch>(find.byType(Switch))) {
          expect(element.value, isFalse);
          expect(element.onChanged, isNull);
        }
        expect(find.text('Reintentar'), findsOneWidget);
        expect(server.writes, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'focus reminders retain native settings and confirmed frequency without fake postponed sessions',
    (tester) async {
      final server = SettingsServer();
      server.preferences['notifications_enabled'] = true;
      final reminders = remindersFor(server, RecordingReminders());
      addTearDown(reminders.dispose);
      Widget page() => EunoraFocusRemindersPage(
        key: UniqueKey(),
        settings: server.settings,
        reminders: reminders,
      );
      await open(tester, page(), width: 320);
      expect(tester.widget<Switch>(find.byType(Switch).at(1)).value, isFalse);
      expect(
        tester.widget<Switch>(find.byType(Switch).at(1)).onChanged,
        isNull,
      );
      await tap(tester, find.text('Antes de una actividad'));
      await tap(tester, find.text('30 minutos antes'));
      expect(
        (await LocalContent(server.api)
            .read('reminders', 'settings'))['lead_minutes'],
        30,
      );
      await tap(tester, find.text('Frecuente'));
      expect(server.preferences['max_per_24_hours'], 4);
      await tap(tester, find.text('Equilibrada'));
      expect(server.preferences['max_per_24_hours'], 2);
      await tap(tester, find.text('Suave'));
      expect(server.preferences['max_per_24_hours'], 1);
      await tester.ensureVisible(find.byType(Switch).first);
      await tap(tester, find.byType(Switch).first);
      expect(
        (await LocalContent(server.api).read('reminders', 'settings'))['focus'],
        isFalse,
      );
      await tester.pumpWidget(MaterialApp(home: page()));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
      expect(find.text('30 minutos antes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BE9 edits the recreational reference without changing other preferences',
    (tester) async {
      final server = SettingsServer();
      server.preferences['general_usage_capture'] = {
        'supported': true,
        'enabled': true,
      };
      server.intention = {
        'area': 'social_media',
        'statement_key': 'eunora.social_media.mindful_use.v1',
      };
      await server.api.sessions.connect();
      await open(
        tester,
        EunoraInterventionsPage(settings: server.settings),
        width: 320,
      );
      await tap(tester, find.text('Editar'));
      expect(find.text('Límite recreativo'), findsWidgets);
      await tester.enterText(find.byType(TextFormField), '45');
      await tester.pump();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(server.writes.single, {'recreational_daily_limit_seconds': 2700});
      expect(server.preferences['max_per_24_hours'], 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'interventions persist activation and frequency without unsupported controls',
    (tester) async {
      final server = SettingsServer();
      await server.api.sessions.connect();
      var history = 0;
      Widget page() => EunoraInterventionsPage(
        key: UniqueKey(),
        settings: server.settings,
        onOpenHistory: () async {
          history++;
        },
      );
      await open(tester, page());
      expect(find.byType(Switch), findsOneWidget);
      expect(find.text('Reflexivo'), findsNothing);
      expect(find.text('Al desviarme de mi intención'), findsNothing);
      expect(find.text('Horario sin sugerencias'), findsNothing);
      await tap(tester, find.byType(Switch));
      expect(server.preferences['suggestions_enabled'], isFalse);
      await tap(tester, find.byType(Switch));
      expect(server.preferences['suggestions_enabled'], isTrue);
      expect(server.preferences['intention_deviation_enabled'], isTrue);
      expect(server.preferences['support_style'], 'brief');
      await tap(tester, find.text('Más frecuente'));
      expect(server.preferences['max_per_24_hours'], 4);
      await tap(tester, find.text('Más tranquila'));
      expect(server.preferences['max_per_24_hours'], 1);
      await tap(tester, find.text('Ver mis intervenciones'));
      expect(history, 1);
      await tester.pumpWidget(MaterialApp(home: page()));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(
        find.descendant(
          of: row('Más tranquila'),
          matching: find.byIcon(Icons.radio_button_checked),
        ),
        findsOneWidget,
      );
      expect(
        server.writes.every(
          (body) => body.keys.every(
            (key) => [
              'suggestions_enabled',
              'intention_deviation_enabled',
              'support_style',
              'max_per_24_hours',
            ].contains(key),
          ),
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Privacy revokes only the chosen consent, preserves grants and delegates data control with confirmation',
    (tester) async {
      final server = SettingsServer();
      server.consent.addAll({
        'usage_metrics_processing': true,
        'model_training': true,
        'wellbeing_history': true,
      });
      final reminders = remindersFor(server, RecordingReminders());
      addTearDown(reminders.dispose);
      final platform = UsagePlatform();
      final usage = UsageCaptureController(
        settings: server.settings,
        focus: reminders.focus,
        platform: platform,
      );
      addTearDown(usage.dispose);
      Widget page() => EunoraPrivacyPage(
        key: UniqueKey(),
        usagePermission: false,
        onUsagePermissionChanged: (_) {},
        settings: server.settings,
        reminders: reminders,
        usageCapture: usage,
        privacy: ProfilePrivacy(server.api),
      );
      await open(tester, page());
      await tap(
        tester,
        find.byKey(const Key('consent-usage_metrics_processing')),
      );
      expect(server.consent['usage_metrics_processing'], isFalse);
      expect(platform.paused, isTrue);
      expect(server.consent['model_training'], isTrue);
      expect(server.consent['wellbeing_history'], isTrue);
      await tester.pumpWidget(MaterialApp(home: page()));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EunoraProfileToggleRow>(
              find.byKey(const Key('consent-usage_metrics_processing')),
            )
            .value,
        isFalse,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraProfileDataPage(privacy: ProfilePrivacy(server.api)),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Eliminar perfil y datos'));
      expect(find.byType(EunoraProfileDataPage), findsOneWidget);
      expect(
        tester
            .widget<ButtonStyleButton>(find.byKey(const Key('delete-profile')))
            .onPressed,
        isNull,
      );

      final acknowledgment = find.byKey(
        const Key('acknowledge-profile-deletion'),
      );

      await tester.ensureVisible(acknowledgment);
      await tester.tap(acknowledgment);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('delete-profile')));
      await tester.pumpAndSettle();

      await tap(tester, find.text('Eliminar perfil y todos sus datos'));
      expect(find.byKey(const Key('confirm-profile-deletion')), findsOneWidget);
      await tap(tester, find.text('Cancelar'));
      expect(server.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'agenda switch cancels only agenda and keeps unique native reminders',
    (tester) async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      try {
        await open(
          tester,
          EunoraNotificationsPage(
            settings: ApiSettings(h.api),
            reminders: h.controller,
          ),
        );
        expect(find.text('Permisos y opciones de avisos'), findsNothing);
        final before = (h.native.current!['items'] as List)
            .where((item) => item['kind'] != 'agenda')
            .map((item) => item['key'])
            .toSet();
        expect(before, isNotEmpty);
        await tap(
          tester,
          find.descendant(of: row('Agenda'), matching: find.byType(Switch)),
        );
        expect(h.controller.choices['agenda'], isFalse);
        final alarms = h.native.current!['items'] as List;
        expect(alarms.where((item) => item['kind'] == 'agenda'), isEmpty);
        expect(alarms.map((item) => item['key']).toSet(), before);
        expect(alarms.map((item) => item['key']).toSet().length, alarms.length);
        expect(toggle(tester, 'Agenda').value, isFalse);
        expect(tester.takeException(), isNull);
      } finally {
        h.controller.detach();
      }
    },
  );

  testWidgets(
    'unconfirmed scheduling shows an explicit warning without losing saved choices',
    (tester) async {
      final server = SettingsServer();
      await server.api.sessions.connect();
      server.preferences['notifications_enabled'] = true;
      final reminders = remindersFor(server, RecordingReminders())
        ..error = 'No pudimos confirmar los avisos.';
      addTearDown(reminders.dispose);
      await open(
        tester,
        EunoraNotificationsPage(
          settings: server.settings,
          reminders: reminders,
        ),
      );
      expect(toggle(tester, 'Agenda').value, isTrue);
      expect(
        find.text('La programación de avisos necesita volver a comprobarse.'),
        findsOneWidget,
      );
      expect(find.text('Reintentar programación'), findsOneWidget);
      expect(reminders.error, isNotNull);
      expect(server.preferences['notifications_enabled'], isTrue);
      expect(server.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final focusPage in [false, true]) {
    testWidgets(
      'retry reconciles a temporary native scheduling failure in ${focusPage ? 'focus reminders' : 'notifications'} without duplicate alarms',
      (tester) async {
        final h = ReminderServer();
        addTearDown(h.controller.dispose);
        h.native.beforeReplace = () async {
          throw StateError('temporary scheduling failure');
        };
        await h.start();
        try {
          expect(h.controller.error, isNotNull);
          expect(h.native.current, isNull);
          await open(
            tester,
            focusPage
                ? EunoraFocusRemindersPage(
                    settings: ApiSettings(h.api),
                    reminders: h.controller,
                  )
                : EunoraNotificationsPage(
                    settings: ApiSettings(h.api),
                    reminders: h.controller,
                  ),
          );
          Switch master() => tester.widget<Switch>(find.byType(Switch).first);
          // A scheduling failure must not switch off a saved preference.
          // The explicit error and empty native schedule describe delivery.
          expect(master().value, isTrue);
          if (focusPage) {
            expect(master().onChanged, isNotNull);
            expect(h.controller.choices['focus'], isTrue);
            expect(find.text(h.controller.error!), findsOneWidget);
          } else {
            expect(
              find.text(
                'La programación de avisos necesita volver a comprobarse.',
              ),
              findsOneWidget,
            );
          }
          final retryLabel = focusPage
              ? 'Reintentar'
              : 'Reintentar programación';

          final release = Completer<void>();
          h.native.beforeReplace = () => release.future;
          final attempts = h.native.calls.where((c) => c == 'replace').length;
          int preferenceReads() => h.requests
              .where(
                (r) =>
                    r.method == 'GET' &&
                    r.url.path.endsWith('/intervention-preferences'),
              )
              .length;
          final reads = preferenceReads();
          final retry = tester
              .widget<TextButton>(find.widgetWithText(TextButton, retryLabel))
              .onPressed!;
          retry();
          retry(); // Repeated input before the disabled button has rebuilt.
          // Let the asynchronous API reconciliation reach the native gate
          // before inspecting the loading state; no real-time sleeps.
          for (
            var i = 0;
            i < 10 &&
                h.native.calls.where((c) => c == 'replace').length == attempts;
            i++
          ) {
            await tester.pump();
          }
          expect(find.byType(LinearProgressIndicator), findsOneWidget);
          expect(master().onChanged, isNull);
          expect(
            h.native.calls.where((c) => c == 'replace').length,
            attempts + 1,
          );
          expect(h.native.current, isNull);
          release.complete();
          await tester.pumpAndSettle();

          expect(h.controller.error, isNull);
          expect(find.text(retryLabel), findsNothing);
          expect(master().value, isTrue);
          expect(master().onChanged, isNotNull);
          expect(
            preferenceReads(),
            reads + 2,
          ); // Reconciliation, then confirmed UI state.
          expect(h.native.snapshots, hasLength(1));
          final alarms = h.native.current!['items'] as List;
          expect(alarms, isNotEmpty);
          expect(
            alarms.map((item) => item['key']).toSet().length,
            alarms.length,
          );
          expect(
            h.native.calls.where((c) => c == 'replace').length,
            attempts + 1,
          );
          expect(
            h.requests.every(
              (r) =>
                  r.method == 'GET' ||
                  r.url.path.endsWith('/sessions/anonymous'),
            ),
            isTrue,
          );
          expect(tester.takeException(), isNull);
        } finally {
          h.controller.detach();
        }
      },
    );
  }

  testWidgets(
    'a failed revocation keeps confirmed consent visible and paused capture until explicit retry',
    (tester) async {
      final server = SettingsServer()..failConsentWrite = true;
      server.consent.addAll({
        'usage_metrics_processing': true,
        'model_training': true,
        'wellbeing_history': true,
      });
      final reminders = remindersFor(server, RecordingReminders());
      addTearDown(reminders.dispose);
      final platform = UsagePlatform();
      final usage = UsageCaptureController(
        settings: server.settings,
        focus: reminders.focus,
        platform: platform,
      );
      addTearDown(usage.dispose);
      await open(
        tester,
        EunoraPrivacyPage(
          usagePermission: false,
          onUsagePermissionChanged: (_) {},
          settings: server.settings,
          usageCapture: usage,
          reminders: reminders,
        ),
      );
      final control = find.byKey(const Key('consent-usage_metrics_processing'));
      await tap(tester, control);
      expect(platform.paused, isTrue);
      expect(server.consent['usage_metrics_processing'], isTrue);
      expect(tester.widget<EunoraProfileToggleRow>(control).value, isTrue);
      expect(tester.widget<EunoraProfileToggleRow>(control).onChanged, isNull);
      expect(find.text('Reintentar'), findsOneWidget);
      server.failConsentWrite = false;
      await tap(tester, find.text('Reintentar'));
      await tap(tester, control);
      expect(server.consent['usage_metrics_processing'], isFalse);
      expect(server.consent['model_training'], isTrue);
      expect(server.consent['wellbeing_history'], isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
