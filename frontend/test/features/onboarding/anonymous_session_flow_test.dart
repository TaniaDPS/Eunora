import 'dart:convert';

import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/app/eunora_app.dart';
import 'package:eunora/app/eunora_shell.dart';
import 'package:eunora/core/api/api_settings.dart';
import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/features/auth/auth.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/features/profile/profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_client_test.dart' show MemoryCredentials;
import '../../core/session_recovery_test.dart' show SessionServer;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  AppDependencies dependencies(
    ApiTransport transport,
    MemoryCredentials store,
  ) => AppDependencies(
    api: ApiClient(transport, AnonymousSessions(transport, store)),
    homeRepository: EmptyHomeRepository(),
  );

  testWidgets(
    'startup network failure offers retry and restores instead of onboarding',
    (tester) async {
      viewport(tester);
      final server = SessionServer();
      final store = MemoryCredentials();
      await AnonymousSessions(server.transport, store).connect();
      final saved = store.value;
      server.offline = true;
      await tester.pumpWidget(
        EunoraApp(dependencies: dependencies(server.transport, store)),
      );
      await tester.pumpAndSettle();
      expect(find.text('No pudimos recuperar tu sesión'), findsOneWidget);
      expect(find.text('Comenzar otro perfil'), findsNothing);
      expect(store.value, saved);
      server.offline = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('No pudimos recuperar tu sesión'), findsNothing);
      expect(server.profiles, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '401 preserves the credential until a new profile is explicitly confirmed',
    (tester) async {
      viewport(tester);
      final store = MemoryCredentials()
        ..value = jsonEncode({'token': newSessionToken(), 'profile_id': 'old'});
      final saved = store.value;
      var posts = 0;
      final transport = ApiTransport(
        baseUrl: 'http://api/api/v1',
        client: MockClient((request) async {
          if (request.method == 'POST') posts++;
          return http.Response('{}', 401);
        }),
      );
      await tester.pumpWidget(
        EunoraApp(dependencies: dependencies(transport, store)),
      );
      await tester.pumpAndSettle();
      expect(find.text('No pudimos recuperar tu sesión'), findsOneWidget);
      expect(store.value, saved);
      expect(posts, 0);
      await tester.tap(find.text('Comenzar otro perfil'));
      await tester.pumpAndSettle();
      expect(find.text('¿Comenzar con otro perfil?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(store.value, saved);
      expect(posts, 0);
      await tester.tap(find.text('Comenzar otro perfil'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Comenzar otro perfil'),
      );
      await tester.pumpAndSettle();
      expect(store.value, isNull);
      expect(posts, 0);
      expect(find.text('No pudimos recuperar tu sesión'), findsNothing);
    },
  );

  testWidgets(
    'runtime 401 closes product routes without erasing the credential',
    (tester) async {
      viewport(tester);
      final server = SessionServer();
      final store = MemoryCredentials();
      await AnonymousSessions(server.transport, store).connect();
      final deps = dependencies(server.transport, store);
      await tester.pumpWidget(EunoraApp(dependencies: deps));
      await tester.pumpAndSettle();
      final saved = store.value;
      server.active.clear();
      await expectLater(
        deps.api!.request('GET', 'sessions/me'),
        throwsA(isA<ApiException>()),
      );
      await tester.pumpAndSettle();
      expect(find.text('No pudimos recuperar tu sesión'), findsOneWidget);
      expect(store.value, saved);
      expect(server.profiles, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'API onboarding offers real accounts and keeps anonymous access behind the privacy notice',
    (tester) async {
      viewport(tester);
      final server = SessionServer();
      final writes = <String>[];
      Json? savedIntention;
      server.onAuthenticatedRequest = (request) async {
        final path = request.url.path;
        http.Response reply(Object? data, [int status = 200]) =>
            http.Response(jsonEncode(data), status);
        if (request.method == 'GET' && path.endsWith('/privacy/consents')) {
          return reply([
            for (final entry in ApiSettings.onboardingConsentVersions.entries)
              {
                'consent_type': entry.key,
                'is_active': false,
                'is_current': false,
                'required_notice_version': entry.value,
              },
          ]);
        }
        if (request.method == 'PUT' && path.endsWith('/improvement-areas')) {
          writes.add('areas');
          return reply(jsonDecode(request.body));
        }
        if (request.method == 'PATCH' &&
            path.endsWith('/intervention-preferences')) {
          writes.add('preferences');
          return reply(jsonDecode(request.body));
        }
        if (request.method == 'POST' && path.endsWith('/guiding-intentions')) {
          writes.add('intention');
          savedIntention = jsonDecode(request.body) as Json;
          return reply({...savedIntention!, 'id': newClientId()}, 201);
        }
        throw StateError(
          'Unexpected onboarding route: ${request.method} $path',
        );
      };
      final store = MemoryCredentials();
      await tester.pumpWidget(
        EunoraApp(dependencies: dependencies(server.transport, store)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Comenzar'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Continuar'));
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      final permissionNext = find.byKey(
        const Key('permissions-continue-button'),
      );
      await tester.ensureVisible(permissionNext);
      await tester.tap(permissionNext);
      await tester.pumpAndSettle();
      final statement = find.byKey(const Key('onboarding-statement-1'));
      await tester.ensureVisible(statement);
      await tester.tap(statement);
      await tester.pumpAndSettle();
      final next = find.byKey(const Key('accompaniment-continue-button'));
      await tester.tap(next);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account-choice-create')), findsOneWidget);
      expect(server.profiles, isEmpty);
      await tester.tap(find.byKey(const Key('account-choice-create')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EunoraOnboardingCreateAccountPage>(
              find.byType(EunoraOnboardingCreateAccountPage),
            )
            .onRegister,
        isNotNull,
      );
      await tester.ensureVisible(find.byKey(const Key('create-sign-in')));
      await tester.tap(find.byKey(const Key('create-sign-in')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EunoraOnboardingSignInPage>(
              find.byType(EunoraOnboardingSignInPage),
            )
            .onLogin,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('account-back')));
      await tester.pumpAndSettle();
      expect(server.profiles, isEmpty);
      final anonymousChoice = find.byKey(const Key('account-choice-anonymous'));
      await tester.ensureVisible(anonymousChoice);
      await tester.tap(anonymousChoice);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('anonymous-submit')), findsOneWidget);
      expect(find.text('Crear cuenta'), findsNothing);
      expect(find.text('Iniciar sesión'), findsNothing);
      expect(server.profiles, isEmpty);
      expect(store.value, isNull);
      await tester.enterText(find.byType(TextField), 'Luz');
      final submit = find.byKey(const Key('anonymous-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(server.profiles, isEmpty);
      final notice = find.byKey(const Key('anonymous-privacy-notice'));
      await tester.ensureVisible(notice);
      await tester.tap(notice);
      await tester.pump();
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(server.profiles, hasLength(1));
      expect(find.byKey(const Key('anonymous-submit')), findsNothing);
      expect(find.byType(EunoraShell), findsOneWidget);
      expect(writes, ['areas', 'preferences', 'intention']);
      expect(savedIntention?['statement_kind'], 'preset');
      expect(savedIntention?['statement_key'], isNotEmpty);
      expect(find.text('Reintentar'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'recovering a lost revocation response notifies once and opens session recovery',
    (tester) async {
      viewport(tester);
      final server = SessionServer()..loseRevocation = true;
      final store = MemoryCredentials();
      await AnonymousSessions(server.transport, store).connect();
      final deps = dependencies(server.transport, store);
      await tester.pumpWidget(EunoraApp(dependencies: deps));
      await tester.pumpAndSettle();
      final session = deps.api!.sessions;
      var notifications = 0;
      session.addListener(() => notifications++);
      await expectLater(session.revoke(), throwsA(isA<ApiException>()));
      expect(notifications, 0);
      expect(server.revocations, 1);
      expect((jsonDecode(store.value!) as Json)['revocation_pending'], isTrue);
      expect(find.text('No pudimos recuperar tu sesión'), findsNothing);
      await expectLater(
        deps.api!.request('GET', 'sessions/me'),
        throwsA(isA<SessionRecoveryException>()),
      );
      await tester.pumpAndSettle();
      expect(notifications, 1);
      expect(find.text('No pudimos recuperar tu sesión'), findsOneWidget);
      expect(find.text('Comenzar otro perfil'), findsOneWidget);
      expect((jsonDecode(store.value!) as Json)['revoked'], isTrue);
      await session.revoke();
      await expectLater(
        session.restore(),
        throwsA(isA<SessionRecoveryException>()),
      );
      expect(notifications, 1);
      expect(server.revocations, 1);
      expect(server.profiles, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('API account view exposes real rotation and no simulated login', (
    tester,
  ) async {
    viewport(tester);
    final server = SessionServer();
    final store = MemoryCredentials();
    final session = AnonymousSessions(server.transport, store);
    await session.connect();
    final profile = session.profileId;
    await tester.pumpWidget(
      MaterialApp(home: EunoraAccountPage(sessions: session)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Crear cuenta'), findsNothing);
    expect(find.text('Iniciar sesión'), findsNothing);
    expect(find.text('Sesión anónima'), findsOneWidget);
    final rotate = find.byKey(const Key('rotate-anonymous-session'));
    await tester.ensureVisible(rotate);
    await tester.tap(rotate);
    await tester.pumpAndSettle();
    expect(server.rotations, 1);
    expect(session.profileId, profile);
    expect(
      find.text('Credencial renovada. Conservas el mismo perfil.'),
      findsOneWidget,
    );
    final close = find.byKey(const Key('revoke-anonymous-session'));
    await tester.ensureVisible(close);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.text('¿Cerrar esta sesión anónima?'), findsOneWidget);
    expect(server.revocations, 0);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(server.revocations, 0);
    await tester.tap(close);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(server.revocations, 1);
    expect((jsonDecode(store.value!) as Json)['revoked'], isTrue);
    expect(tester.takeException(), isNull);
  });
}
