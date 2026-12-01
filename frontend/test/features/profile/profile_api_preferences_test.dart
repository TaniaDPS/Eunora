import 'dart:async';

import 'package:eunora/core/api/api_focus_sessions.dart';
import 'package:eunora/core/api/api_settings.dart';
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
      find.widgetWithText(EunoraProfileToggleRow, title);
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
      for (final entry in <String, Type>{
        'Privacidad y consentimientos': EunoraPrivacyPage,
        'Notificaciones': EunoraNotificationsPage,
        'Recordatorios de foco': EunoraFocusRemindersPage,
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
    'notifications confirm Android permission and persist only supported choices across reopening',
    (tester) async {
      final server = SettingsServer();
      final native = RecordingReminders();
      final reminders = remindersFor(server, native);
      addTearDown(reminders.dispose);
      Widget page() => EunoraNotificationsPage(
        key: UniqueKey(),
        settings: server.settings,
        reminders: reminders,
      );
      await open(tester, page());
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
      await tap(tester, find.byType(Switch).first);
      expect(native.calls.where((c) => c == 'requestPermission'), hasLength(1));
      expect(server.preferences['notifications_enabled'], isTrue);
      expect(toggle(tester, 'Resumen semanal').value, isFalse);
      expect(toggle(tester, 'Resumen semanal').onChanged, isNull);
      await tap(tester, row('Hábitos y actividades'));
      await tap(tester, row('Intervenciones'));
      final saved = await LocalContent(server.api)
          .read('reminders', 'settings');
      expect(saved['habits'], isFalse);
      expect(saved['agenda'], isFalse);
      expect(saved['interventions'], isFalse);
      expect(saved['postponed'], isFalse);
      final silent = find.text('No molestar');
      await tester.ensureVisible(silent);
      await tester.pumpAndSettle();
      // Existing quiet hours are server values; disabling sends the supported pair.
      await tap(tester, find.byType(Switch).last);
      expect(server.preferences['quiet_start'], isNull);
      expect(server.preferences['quiet_end'], isNull);
      await tester.pumpWidget(MaterialApp(home: page()));
      await tester.pumpAndSettle();
      expect(toggle(tester, 'Hábitos y actividades').value, isFalse);
      expect(toggle(tester, 'Intervenciones').value, isFalse);
      expect(
        server.writes.every((body) => !body.containsKey('weekly_summary')),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'denied Android permission never enables or writes the notification preference',
    (tester) async {
      final server = SettingsServer();
      final native = RecordingReminders()..permission = 'denied';
      final reminders = remindersFor(server, native);
      addTearDown(reminders.dispose);
      await open(
        tester,
        EunoraNotificationsPage(
          settings: server.settings,
          reminders: reminders,
        ),
      );
      await tap(tester, find.byType(Switch).first);
      expect(server.writes, isEmpty);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
      expect(find.textContaining('pendiente o denegado'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed preference write shows confirmed state and permits explicit retry',
    (tester) async {
      final server = SettingsServer()..failPreferences = true;
      final reminders = remindersFor(server, RecordingReminders());
      addTearDown(reminders.dispose);
      await open(
        tester,
        EunoraNotificationsPage(
          settings: server.settings,
          reminders: reminders,
        ),
      );
      await tap(tester, find.byType(Switch).first);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
      expect(find.text('Reintentar'), findsOneWidget);
      server.failPreferences = false;
      await tap(tester, find.text('Reintentar'));
      await tap(tester, find.byType(Switch).first);
      expect(server.preferences['notifications_enabled'], isTrue);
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
    'intervention preferences and history use real support fields without saving unsupported triggers',
    (tester) async {
      final server = SettingsServer();
      var history = 0;
      Widget page() => EunoraInterventionsPage(
        key: UniqueKey(),
        settings: server.settings,
        onOpenHistory: () async {
          history++;
        },
      );
      await open(tester, page());
      for (final title in [
        'Después de mucho tiempo seguido',
        'Si noto un patrón que puede ayudarte',
      ]) {
        expect(toggle(tester, title).onChanged, isNull);
        expect(toggle(tester, title).value, isFalse);
      }
      await tap(tester, row('Al desviarme de mi intención'));
      expect(server.preferences['intention_deviation_enabled'], isFalse);
      await tap(tester, find.text('Reflexivo'));
      expect(server.preferences['support_style'], 'reflective');
      await tap(tester, find.text('Ver mis intervenciones'));
      expect(history, 1);
      await tester.pumpWidget(MaterialApp(home: page()));
      await tester.pumpAndSettle();
      expect(toggle(tester, 'Al desviarme de mi intención').value, isFalse);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Reflexivo'))
            .selected,
        isTrue,
      );
      expect(
        server.writes.every(
          (body) => body.keys.every(
            (k) => ['intention_deviation_enabled', 'support_style'].contains(k),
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
      await tap(tester, find.text('Borrar'));
      expect(find.byType(EunoraProfileDataPage), findsOneWidget);
      await tap(tester, find.text('Eliminar perfil y todos sus datos'));
      expect(find.byKey(const Key('confirm-profile-deletion')), findsOneWidget);
      await tap(tester, find.text('Cancelar'));
      expect(server.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'notification details preserve individual choices and the existing bounded native schedule',
    (tester) async {
      final h = ReminderServer();
      addTearDown(h.controller.dispose);
      await h.start();
      await open(
        tester,
        EunoraNotificationsPage(
          settings: ApiSettings(h.api),
          reminders: h.controller,
        ),
      );
      await tap(tester, find.text('Permisos y opciones de avisos'));
      await tap(tester, find.byKey(const Key('reminder-agenda')));
      expect(h.controller.choices['agenda'], isFalse);
      expect(h.controller.choices['habits'], isTrue);
      final items = h.native.current!['items'] as List;
      expect(items.where((item) => item['kind'] == 'agenda'), isEmpty);
      expect(items.map((item) => item['key']).toSet().length, items.length);
      await tap(tester, find.text('Cerrar'));
      expect(toggle(tester, 'Hábitos y actividades').value, isTrue);
      h.controller.detach();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unconfirmed native delivery is reported instead of showing reminders as active',
    (tester) async {
      final server = SettingsServer();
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
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
      expect(
        tester.widget<Switch>(find.byType(Switch).first).onChanged,
        isNull,
      );
      expect(find.text('No pudimos confirmar los avisos.'), findsOneWidget);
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
          expect(master().value, isFalse);
          expect(master().onChanged, isNull);
          expect(find.text(h.controller.error!), findsOneWidget);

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
              .widget<TextButton>(find.widgetWithText(TextButton, 'Reintentar'))
              .onPressed!;
          retry();
          retry(); // Repeated input before the disabled button has rebuilt.
          await tester.pump();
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
          expect(find.text('Reintentar'), findsNothing);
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
