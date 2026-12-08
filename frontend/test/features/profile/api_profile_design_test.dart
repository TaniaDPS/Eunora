import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/features/auth/auth.dart';
import 'package:eunora/features/onboarding/pages/onboarding_accompaniment_page.dart';
import 'package:eunora/features/profile/pages/api_settings_page.dart';
import 'package:eunora/features/profile/profile.dart';
import 'package:eunora/shared/widgets/eunora_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/account_access_test.dart' show AccountServer, password;
import '../../core/api_client_test.dart' show MemoryCredentials;
import '../../core/api_settings_test.dart' show SettingsServer;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void compact(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Perfil uses the real session in both account indicators', (
    tester,
  ) async {
    compact(tester);
    final api = AccountServer().api(MemoryCredentials());
    final user = EunoraUserStore(persist: false)..setHasAccount(true);
    await api.sessions.connect();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraProfilePage(
          api: api,
          userStore: user,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    Text badge() =>
        tester.widget<Text>(find.byKey(const Key('profile-account-status')));
    expect(
      badge().data,
      'Sin cuenta',
      reason: 'Local onboarding flags do not authenticate an account.',
    );
    await api.sessions.loginAccount('persona@example.org', password);
    await tester.pumpAndSettle();
    expect(badge().data, 'Con cuenta');
    expect(find.text('Conectada'), findsOneWidget);
    expect(find.text('persona@example.org'), findsOneWidget);
    await tester.ensureVisible(find.text('Cuenta y acceso'));
    await tester.tap(find.text('Cuenta y acceso'));
    await tester.pumpAndSettle();
    expect(find.text('Tu cuenta está conectada'), findsOneWidget);
    expect(find.text('Estás usando Eunora sin cuenta'), findsNothing);
    await tester.tap(find.byKey(const Key('profile-back')));
    await tester.pumpAndSettle();
    await api.sessions.logoutAccount();
    await tester.pumpAndSettle();
    expect(badge().data, 'Sin cuenta');
    expect(find.text('Conectada'), findsNothing);
    expect(find.text('persona@example.org'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('API profile subpages keep bottom navigation connected', (
    tester,
  ) async {
    final server = SettingsServer();
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraProfilePage(
          api: server.api,
          userStore: EunoraUserStore(persist: false),
          onTabSelected: (index) => selected = index,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Permisos'));
    await tester.pumpAndSettle();
    expect(find.byType(EunoraPrivacyPage), findsOneWidget);
    await tester.tap(find.text('Inicio'));
    await tester.pumpAndSettle();
    expect(selected, 0);
    expect(find.byType(EunoraPrivacyPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final section in ApiSettingsSection.values) {
    testWidgets('API ${section.name} reuses botanical profile cards at 320px', (
      tester,
    ) async {
      compact(tester);
      final server = SettingsServer();
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraApiSettingsPage(
            settings: server.settings,
            section: section,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(EunoraProfileCard), findsWidgets);
      expect(find.byType(EunoraProfileToggleRow), findsWidgets);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.byType(EunoraBottomNav), findsOneWidget);
      expect(server.writes, isEmpty);
      await tester.ensureVisible(find.byKey(const Key('settings-save')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'onboarding confirmation reuses accompaniment without repeating choices or profile navigation',
    (tester) async {
      compact(tester);
      final server = SettingsServer();
      var completed = false;
      const draft = {
        'frequency': 'calm',
        'improvement_areas': ['rest', 'focus'],
        'time_zone': 'America/Santiago',
      };
      await server.settings.prepareOnboarding(draft);
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraApiSettingsPage(
            settings: server.settings,
            onboarding: draft,
            onCompleted: () => completed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(EunoraOnboardingAccompanimentPage), findsOneWidget);
      expect(find.text('Tus elecciones'), findsOneWidget);
      expect(find.byKey(const Key('frequency-balanced')), findsNothing);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(find.byType(EunoraBottomNav), findsNothing);
      expect(server.writes, isEmpty);
      await tester.tap(find.byKey(const Key('settings-save')));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
      expect(server.areas, ['rest', 'focus']);
      expect(server.preferences['max_per_24_hours'], 1);
      expect(server.consent.values, everyElement(isFalse));
      expect(await server.settings.pendingOnboarding(), isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an obsolete active consent can still be revoked without renewal',
    (tester) async {
      final server = SettingsServer();
      server.consent['usage_metrics_processing'] = true;
      server.stale.add('usage_metrics_processing');
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraApiSettingsPage(
            settings: server.settings,
            section: ApiSettingsSection.privacy,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final toggle = find.descendant(
        of: find.byKey(const Key('consent-usage_metrics_processing')),
        matching: find.byType(Switch),
      );
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.ensureVisible(find.byKey(const Key('settings-save')));
      await tester.tap(find.byKey(const Key('settings-save')));
      await tester.pumpAndSettle();
      expect(server.consent['usage_metrics_processing'], isFalse);
      expect(server.writes.where((w) => w['action'] == 'granted'), isEmpty);
      expect(server.writes.where((w) => w['action'] == 'revoked').length, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'current daily-use consent never asks to accept the notice again',
    (tester) async {
      var changes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EunoraProfileConsentRow(
              state: const {
                'consent_type': 'usage_metrics_processing',
                'is_active': true,
                'is_current': true,
                'notice_version': ApiSettings.generalUsageNoticeVersion,
                'last_action': 'granted',
                'occurred_at': '2026-01-01T00:00:00Z',
              },
              value: true,
              onChanged: (_) => changes++,
            ),
          ),
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('consent-usage_metrics_processing')),
          matching: find.byType(IconButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('renew-consent-usage_metrics_processing')),
        findsNothing,
      );
      expect(changes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'obsolete consent is explicitly reviewed and renewed through the designed card',
    (tester) async {
      compact(tester);
      final server = SettingsServer();
      server.consent['usage_metrics_processing'] = true;
      server.stale.add('usage_metrics_processing');
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraApiSettingsPage(
            settings: ApiSettings(server.api),
            section: ApiSettingsSection.privacy,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = find.byKey(const Key('consent-usage_metrics_processing'));
      expect(tester.widget<EunoraProfileToggleRow>(card).value, isTrue);
      await tester.ensureVisible(card);
      await tester.tap(
        find.descendant(of: card, matching: find.byType(IconButton)),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'El permiso de uso del teléfono se gestiona por separado',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      expect(server.writes, isEmpty);
      final toggle = find.descendant(of: card, matching: find.byType(Switch));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('settings-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-save')));
      await tester.pumpAndSettle();
      expect(server.writes.where((w) => w['action'] == 'granted').length, 1);
      expect(server.stale, isEmpty);
      expect(server.consent['model_training'], isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
