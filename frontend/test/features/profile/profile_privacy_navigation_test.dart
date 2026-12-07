import 'dart:convert';

import 'package:eunora/core/api/api_focus_sessions.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:eunora/core/usage/usage_capture_controller.dart';
import 'package:eunora/features/focus/data/in_memory_focus_task_completion_store.dart';
import 'package:eunora/features/goals/data/shared_goals_repository.dart';

import '../../core/usage_capture_test.dart' show UsagePlatform;

import 'package:eunora/features/profile/pages/profile_data_page.dart';
import 'package:eunora/features/profile/profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_settings_test.dart' show SettingsServer;
import '../../core/privacy_p17_test.dart' show Harness, owner, base;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: child));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'permissions show saved choices without data actions or calendar',
    (tester) async {
      final server = SettingsServer();
      server.consent['wellbeing_history'] = true;
      await open(
        tester,
        EunoraPrivacyPage(
          usagePermission: false,
          onUsagePermissionChanged: (_) {},
          settings: server.settings,
        ),
      );
      expect(find.text('Permisos'), findsOneWidget);
      expect(find.text('Permisos del teléfono'), findsOneWidget);
      expect(find.text('Datos que quieres compartir'), findsOneWidget);
      expect(find.text('Control de tus datos'), findsNothing);
      expect(find.text('Calendario'), findsNothing);
      expect(find.text('Continuar'), findsNothing);
      expect(
        tester
            .widget<EunoraProfileToggleRow>(
              find.byKey(const Key('consent-wellbeing_history')),
            )
            .value,
        isTrue,
      );
      expect(server.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('data actions have separate export and deletion destinations', (
    tester,
  ) async {
    final h = Harness((_) async => http.Response('{}', 500));
    await open(tester, EunoraProfileDataPage(privacy: h.privacy));
    expect(find.text('Datos y privacidad'), findsOneWidget);
    expect(find.text('Lo que Eunora conoce'), findsOneWidget);
    expect(find.byKey(const Key('prepare-profile-export')), findsNothing);
    expect(find.byKey(const Key('delete-profile')), findsNothing);
    await tap(tester, 'Descargar mis datos');
    expect(find.byKey(const Key('prepare-profile-export')), findsOneWidget);
    expect(find.byKey(const Key('delete-profile')), findsNothing);
    await tester.tap(find.byKey(const Key('profile-back')));
    await tester.pumpAndSettle();
    await tap(tester, 'Eliminar perfil y datos');
    expect(find.byKey(const Key('delete-profile')), findsOneWidget);
    expect(find.byKey(const Key('prepare-profile-export')), findsNothing);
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

    await tap(tester, 'Eliminar perfil y todos sus datos');
    expect(find.byKey(const Key('confirm-profile-deletion')), findsOneWidget);
    await tap(tester, 'Cancelar');
    expect(h.requests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'knowledge shows actual counts and readable records without mutations',
    (tester) async {
      final h = Harness(
        (_) async => http.Response(
          jsonEncode({
            'version': 'eunora-profile-export-v1',
            'profile_id': owner,
            'data': {
              'goals': [
                {
                  'id': 'goal-1',
                  'status': 'active',
                  'created_at': '2026-12-01T12:00:00Z',
                },
              ],
              'habits': [],
              'focus_sessions': [],
              'wellbeing_check_ins': [],
              'usage_metrics': [],
              'agenda_items': [],
              'preferences': [],
            },
          }),
          200,
        ),
      );
      await h.api.sessions.restore();
      await open(tester, EunoraProfileDataPage(privacy: h.privacy));
      await tap(tester, 'Lo que Eunora conoce');
      expect(find.text('1 objetivo · 0 hábitos'), findsOneWidget);
      await tap(tester, 'Objetivos y hábitos');
      expect(find.text('Objetivo sin título local'), findsOneWidget);
      expect(find.text('Activo'), findsOneWidget);
      expect(find.textContaining('goal-1'), findsNothing);
      expect(h.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed knowledge read never invents empty counts', (
    tester,
  ) async {
    final h = Harness((_) async => http.Response('{}', 503));
    await h.api.sessions.restore();
    await open(tester, EunoraProfileDataPage(privacy: h.privacy));
    await tap(tester, 'Lo que Eunora conoce');
    expect(find.text('No pudimos consultar tus datos.'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('0 objetivos · 0 hábitos'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('prepared download is removed when the session is invalidated', (
    tester,
  ) async {
    final h = Harness(
      (_) async => http.Response(
        jsonEncode({
          'version': 'eunora-profile-export-v1',
          'profile_id': owner,
          'data': {},
        }),
        200,
      ),
    );
    await h.api.sessions.restore();
    await open(
      tester,
      EunoraProfileDataPage(
        privacy: h.privacy,
        section: ProfileDataSection.download,
      ),
    );
    await tap(tester, 'Preparar copia JSON');
    expect(find.text('Copiar JSON'), findsOneWidget);
    h.api.sessions.invalidate();
    await tester.pumpAndSettle();
    expect(find.text('Copiar JSON'), findsNothing);
    expect(find.text('Guardar archivo'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'knowledge uses local intention titles and back returns to categories',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'eunora.content.$base.$owner.intentions.i1',
        jsonEncode({'title': 'Estudiar con calma'}),
      );
      var reads = 0;
      final h = Harness(
        (_) async => http.Response(
          jsonEncode({
            'version': 'eunora-profile-export-v1',
            'profile_id': owner,
            'data': {
              'profile': [
                {
                  'improvement_areas': ['focus'],
                },
              ],
              'guiding_intentions': [
                {
                  'id': 'id-1',
                  'client_guiding_intention_id': 'i1',
                  'area': 'focus_study',
                },
              ],
            },
          }),
          200,
        ),
      );
      await h.api.sessions.restore();
      await open(tester, EunoraProfileDataPage(privacy: h.privacy));
      await tap(tester, 'Lo que Eunora conoce');
      reads = h.requests.where((r) => r.url.path.endsWith('/export')).length;
      await tap(tester, 'Tus preferencias');
      expect(
        h.requests.where((r) => r.url.path.endsWith('/export')).length,
        reads,
      );
      expect(find.text('Estudiar con calma'), findsOneWidget);
      expect(find.text('Áreas elegidas: Estudio y enfoque'), findsOneWidget);
      await tester.tap(find.byKey(const Key('profile-back')));
      await tester.pumpAndSettle();
      expect(find.text('Objetivos y hábitos'), findsOneWidget);
      expect(find.text('Control de tus datos'), findsNothing);
      h.api.sessions.invalidate();
      await tester.pumpAndSettle();
      expect(find.text('Objetivos y hábitos'), findsNothing);
    },
  );

  UsageCaptureController captureFor(
    SettingsServer server,
    UsagePlatform native,
  ) {
    final tasks = InMemoryFocusTaskCompletionStore();
    return UsageCaptureController(
      settings: server.settings,
      platform: native,
      focus: ApiFocusSessions(
        server.api,
        LocalContent(server.api),
        SharedGoalsRepository(taskCompletionStore: tasks),
        tasks,
      ),
    );
  }

  testWidgets(
    'phone settings are read again without changing consent choices',
    (tester) async {
      final server = SettingsServer();
      final native = UsagePlatform();
      final capture = captureFor(server, native);
      addTearDown(capture.dispose);
      await open(
        tester,
        EunoraPrivacyPage(
          usagePermission: false,
          onUsagePermissionChanged: (_) {},
          settings: server.settings,
          usageCapture: capture,
        ),
      );
      expect(find.text('Concedido'), findsOneWidget);
      native.permission = 'denied';
      await tap(tester, 'Configurar ›');
      expect(native.calls.any((c) => c['method'] == 'openSettings'), isTrue);
      expect(find.text('No concedido'), findsOneWidget);
      expect(find.text('Configurar ›'), findsOneWidget);
      expect(server.writes, isEmpty);
    },
  );

  testWidgets('pause does not claim capture is enabled without consent', (
    tester,
  ) async {
    final server = SettingsServer();
    await server.settings.consents();
    final native = UsagePlatform()..state = 'consent_required';
    final capture = captureFor(server, native);
    addTearDown(capture.dispose);
    final h = Harness((_) async => http.Response('{}', 500));
    await open(
      tester,
      EunoraProfileDataPage(
        privacy: h.privacy,
        usageCapture: capture,
        section: ProfileDataSection.pause,
      ),
    );
    expect(find.text('Captura habilitada'), findsNothing);
    expect(
      find.text('Falta autorizar Estadísticas de uso en Permisos.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('profile-capture-toggle')))
          .onPressed,
      isNull,
    );
    expect(find.text('Reanudar captura'), findsNothing);
    expect(server.writes, isEmpty);
  });

  testWidgets(
    'profile pause and resume use the current consent without writing it again',
    (tester) async {
      final server = SettingsServer();
      server.consent['usage_metrics_processing'] = true;
      await server.settings.consents();
      final native = UsagePlatform();
      final capture = captureFor(server, native);
      addTearDown(capture.dispose);
      final h = Harness((_) async => http.Response('{}', 500));
      await open(
        tester,
        EunoraProfileDataPage(
          privacy: h.privacy,
          usageCapture: capture,
          section: ProfileDataSection.pause,
        ),
      );
      await tap(tester, 'Pausar captura');
      expect(native.paused, isTrue);
      expect(native.running, isFalse);
      expect(find.text('Captura pausada'), findsOneWidget);
      await capture.refresh();
      await tester.pumpAndSettle();
      expect(native.paused, isTrue);
      await tap(tester, 'Reanudar captura');
      expect(native.paused, isFalse);
      expect(find.text('Pausar captura'), findsOneWidget);
      expect(server.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pause distinguishes failed verification from missing consent', (
    tester,
  ) async {
    final server = SettingsServer();
    await server.settings.consents();
    final native = UsagePlatform();
    final capture = captureFor(server, native);
    addTearDown(capture.dispose);
    final h = Harness((_) async => http.Response('{}', 500));
    await open(
      tester,
      EunoraProfileDataPage(
        privacy: h.privacy,
        usageCapture: capture,
        section: ProfileDataSection.pause,
      ),
    );
    for (final state in [
      'confirmation_required',
      'background_unavailable',
      'storage_or_platform_error',
    ]) {
      native.state = state;
      await capture.poll();
      await tester.pumpAndSettle();
      expect(find.text('Captura habilitada'), findsNothing);
      expect(
        find.text('Falta autorizar Estadísticas de uso en Permisos.'),
        findsNothing,
      );
      expect(
        find.text(
          'No pudimos confirmar el estado de la captura. Actualiza para comprobarlo.',
        ),
        findsOneWidget,
      );
    }
  });
}
