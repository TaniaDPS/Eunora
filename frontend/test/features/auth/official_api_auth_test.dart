import 'dart:async';
import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/features/auth/auth.dart';
import 'package:eunora/features/profile/profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/account_access_test.dart' show AccountServer, password;
import '../../core/api_client_test.dart' show MemoryCredentials;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void compact(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> fillRegistration(
    WidgetTester tester, {
    String secret = password,
  }) async {
    for (final entry in {
      'create-name': 'Nombre privado',
      'create-email': 'persona@example.org',
      'create-password': secret,
      'create-confirm-password': secret,
    }.entries) {
      await tester.enterText(find.byKey(Key(entry.key)), entry.value);
    }
    await tester.ensureVisible(find.byKey(const Key('create-consent')));
    await tester.tap(find.byKey(const Key('create-consent')));
    await tester.ensureVisible(find.byKey(const Key('create-submit')));
    await tester.tap(find.byKey(const Key('create-submit')));
  }

  for (final length in [7, 8, 24, 25]) {
    testWidgets('registration validates the $length character boundary', (
      tester,
    ) async {
      var completed = false;
      String? submitted;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraOnboardingCreateAccountPage(
            onRegister: (_, _, secret) async => submitted = secret,
            onFinished: (_) => completed = true,
            onSignIn: () {},
            onAnonymous: () {},
          ),
        ),
      );
      final secret = List.filled(length, 'x').join();
      await fillRegistration(tester, secret: secret);
      await tester.pumpAndSettle();
      final valid = length >= 8 && length <= 24;
      expect(completed, valid);
      expect(submitted, valid ? secret : isNull);
      expect(
        find.text('La contraseña debe tener entre 8 y 24 caracteres.'),
        valid ? findsNothing : findsOneWidget,
      );
    });
  }

  for (final secret in [
    'Clave123',
    'Una contraseña anterior de más de 24 caracteres',
  ]) {
    testWidgets('login accepts ${secret.length} characters', (tester) async {
      String? submitted;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraOnboardingSignInPage(
            onLogin: (_, secret) async => submitted = secret,
            onFinished: (_) {},
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('sign-in-email-field')),
        'persona@example.org',
      );
      await tester.enterText(
        find.byKey(const Key('sign-in-password-field')),
        secret,
      );
      await tester.ensureVisible(find.byKey(const Key('sign-in-submit')));
      await tester.tap(find.byKey(const Key('sign-in-submit')));
      await tester.pumpAndSettle();
      expect(submitted, secret);
    });
  }

  testWidgets(
    'official login waits, disables controls and calls the API once',
    (tester) async {
      compact(tester);
      final server = AccountServer(), store = MemoryCredentials();
      final api = server.api(store);
      final release = Completer<void>();
      var completed = false, calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraOnboardingSignInPage(
            onLogin: (email, secret) async {
              calls++;
              await release.future;
              await api.sessions.loginAccount(email, secret);
            },
            onFinished: (_) => completed = true,
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('sign-in-email-field')),
        'persona@example.org',
      );
      await tester.enterText(
        find.byKey(const Key('sign-in-password-field')),
        password,
      );
      final submit = find.byKey(const Key('sign-in-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(find.text('Iniciando sesión…'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('sign-in-email-field')))
            .enabled,
        isFalse,
      );
      expect(tester.widget<ElevatedButton>(submit).onPressed, isNull);
      expect(completed, isFalse);
      release.complete();
      await tester.pumpAndSettle();
      expect(completed, isTrue);
      expect(calls, 1);
      expect(api.sessions.accountEmail, 'persona@example.org');
      expect(store.value, isNot(contains(password)));
      expect(find.byType(EunoraAccountBackdrop), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'official registration sends credentials and keeps the name local',
    (tester) async {
      compact(tester);
      final server = AccountServer(), store = MemoryCredentials();
      final api = server.api(store);
      EunoraOnboardingAccountResult? result;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraOnboardingCreateAccountPage(
            onRegister: (name, email, secret) =>
                api.sessions.registerAccount(email, secret),
            onFinished: (value) => result = value,
            onSignIn: () {},
            onAnonymous: () {},
          ),
        ),
      );
      await fillRegistration(tester);
      await tester.pumpAndSettle();
      expect(result?.displayName, 'Nombre privado');
      final request = server.requests.singleWhere(
        (r) => r.url.path.endsWith('/auth/register'),
      );
      expect(jsonDecode(request.body), {
        'email': 'persona@example.org',
        'password': password,
      });
      expect(
        server.requests.every((r) => !r.body.contains('Nombre privado')),
        isTrue,
      );
      expect(api.sessions.accountEmail, 'persona@example.org');
      expect(find.byType(EunoraAccountBackdrop), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final status in [409, 422]) {
    testWidgets(
      'registration $status remains in the designed form without success',
      (tester) async {
        compact(tester);
        final server = AccountServer(), store = MemoryCredentials();
        final transport = ApiTransport(
          baseUrl: 'https://api/api/v1',
          client: MockClient((request) {
            if (request.url.path.endsWith('/auth/register')) {
              return Future.value(server.reply({}, status));
            }
            return server.send(request);
          }),
        );
        final sessions = AnonymousSessions(transport, store);
        var completed = false;
        await tester.pumpWidget(
          MaterialApp(
            home: EunoraOnboardingCreateAccountPage(
              onRegister: (name, email, secret) =>
                  sessions.registerAccount(email, secret),
              onFinished: (_) => completed = true,
              onSignIn: () {},
              onAnonymous: () {},
            ),
          ),
        );
        await fillRegistration(tester);
        await tester.pumpAndSettle();
        expect(completed, isFalse);
        expect(find.byKey(const Key('create-error')), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('create-email')))
              .enabled,
          isTrue,
        );
        expect(find.byType(EunoraAccountBackdrop), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'profile opens official login with confirmed anonymous account switch',
    (tester) async {
      compact(tester);
      final server = AccountServer(), store = MemoryCredentials();
      final api = server.api(store);
      await api.sessions.connect();
      final saved = store.value;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAccountPage(
            api: api,
            sessions: api.sessions,
            userStore: EunoraUserStore(persist: false),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Iniciar sesión'));
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(store.value, saved);
      expect(
        server.requests.where((r) => r.url.path.endsWith('/auth/login')),
        isEmpty,
      );
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cambiar de cuenta'));
      await tester.pumpAndSettle();
      expect(find.byType(EunoraOnboardingSignInPage), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('sign-in-email-field')),
        'persona@example.org',
      );
      await tester.enterText(
        find.byKey(const Key('sign-in-password-field')),
        password,
      );
      await tester.ensureVisible(find.byKey(const Key('sign-in-submit')));
      await tester.tap(find.byKey(const Key('sign-in-submit')));
      await tester.pumpAndSettle();
      expect(find.text('persona@example.org'), findsOneWidget);
      expect(find.text('Tu cuenta está conectada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'profile registration uses the official page and updates the real account state',
    (tester) async {
      compact(tester);
      final server = AccountServer(), store = MemoryCredentials();
      final api = server.api(store);
      final user = EunoraUserStore(persist: false);
      await api.sessions.connect();
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAccountPage(
            api: api,
            sessions: api.sessions,
            userStore: user,
          ),
        ),
      );
      await tester.ensureVisible(find.text('Crear cuenta'));
      await tester.tap(find.text('Crear cuenta'));
      await tester.pumpAndSettle();
      expect(find.byType(EunoraOnboardingCreateAccountPage), findsOneWidget);
      await fillRegistration(tester);
      await tester.pumpAndSettle();
      expect(user.displayName, 'Nombre Privado');
      expect(find.text('persona@example.org'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('real login never fabricates a Google session', (tester) async {
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingSignInPage(
          onLogin: (_, _) async {},
          onFinished: (_) => completed = true,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('sign-in-google')));
    await tester.pumpAndSettle();
    expect(completed, isFalse);
    expect(find.text('Sesión iniciada'), findsNothing);
    expect(find.byKey(const Key('sign-in-error')), findsOneWidget);
  });
}
