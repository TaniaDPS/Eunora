import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../core/api_client_test.dart' show MemoryCredentials;

void main() {
  test(
    'verification uses the same owner and preserves session on wrong code',
    () async {
      final requests = <http.Request>[];
      final sessions = AnonymousSessions(
        ApiTransport(
          baseUrl: 'https://example.org/api/v1',
          client: MockClient((request) async {
            requests.add(request);
            if (request.url.path.endsWith('/sessions/anonymous')) {
              return http.Response('{"profile_id":"owner"}', 201);
            }
            if (request.url.path.endsWith('/status')) {
              return http.Response('{"enabled":true,"verified":false}', 200);
            }
            if (request.url.path.endsWith('/confirm')) {
              return http.Response('{}', 401);
            }
            return http.Response('{}', 202);
          }),
        ),
        MemoryCredentials(),
      );
      expect((await sessions.emailVerificationStatus()).enabled, isTrue);
      await sessions.verifyEmailCode(
        'test@example.org',
        expectedProfileId: 'owner',
      );
      await expectLater(
        sessions.verifyEmailCode(
          'test@example.org',
          expectedProfileId: 'owner',
          code: '123456',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(sessions.profileId, 'owner');
      expect(
        requests[1].headers['authorization'],
        requests[3].headers['authorization'],
      );
      final count = requests.length;
      await expectLater(
        sessions.verifyEmailCode(
          'test@example.org',
          expectedProfileId: 'other',
        ),
        throwsA(isA<SessionRecoveryException>()),
      );
      expect(requests.length, count);
    },
  );

  testWidgets('recovery confirms a new password without a bearer or login', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final credentials = MemoryCredentials();
    final sessions = AnonymousSessions(
      ApiTransport(
        baseUrl: 'https://example.org/api/v1',
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/verify')) {
            if (jsonDecode(request.body)['code'] != '123456') {
              return http.Response('{}', 401);
            }
            return http.Response(jsonEncode({'reset_token': 'x' * 43}), 200);
          }
          return http.Response(
            '{}',
            request.url.path.endsWith('/request') ? 202 : 200,
          );
        }),
      ),
      credentials,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => EunoraEmailCodePage(
                      sessions: sessions,
                      email: 'test@example.org',
                      resetPassword: true,
                    ),
                  ),
                ),
                child: const Text('Abrir'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('email-code-send')));
    await tester.pumpAndSettle();
    expect(find.textContaining('correo no deseado'), findsOneWidget);
    expect(find.byKey(const Key('email-code-password')), findsNothing);
    final code = find.byKey(const Key('email-code-value'));
    await tester.ensureVisible(code);
    await tester.enterText(code, '000000');
    final verify = find.byKey(const Key('email-code-confirm'));
    await tester.ensureVisible(verify);
    await tester.tap(verify);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('email-code-password')), findsNothing);
    await tester.ensureVisible(code);
    await tester.enterText(code, '123456');
    await tester.ensureVisible(verify);
    await tester.tap(verify);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('email-code-password')), findsOneWidget);
    for (final entry in {
      'email-code-password': 'NuevaClave123',
      'email-code-confirm-password': 'NuevaClave123',
    }.entries) {
      final field = find.byKey(Key(entry.key));
      await tester.ensureVisible(field);
      await tester.enterText(field, entry.value);
    }
    final confirm = find.byKey(const Key('email-code-confirm'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Abrir'), findsOneWidget);
    expect(requests.length, 4);
    expect(requests.every((r) => r.headers['authorization'] == null), isTrue);
    expect(jsonDecode(requests.last.body), {
      'email': 'test@example.org',
      'reset_token': 'x' * 43,
      'password': 'NuevaClave123',
    });
    expect(credentials.value, isNull);
  });
  for (final entry in {
    'account_not_found': 'Este correo no está registrado.',
    'account_uses_google':
        'Esta cuenta utiliza Google. Inicia sesión con Google.',
    'email_not_verified': 'Tu correo no está verificado. Inicia sesión y verifícalo desde Cuenta y acceso.',
  }.entries) {
    testWidgets('recovery stays on email step for ${entry.key}', (
      tester,
    ) async {
      final sessions = AnonymousSessions(
        ApiTransport(
          baseUrl: 'https://example.org/api/v1',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'error': {'code': entry.key},
              }),
              409,
            ),
          ),
        ),
        MemoryCredentials(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraEmailCodePage(
            sessions: sessions,
            email: 'test@example.org',
            resetPassword: true,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('email-code-send')));
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(find.byKey(const Key('email-code-email')), findsOneWidget);
      expect(find.byKey(const Key('email-code-value')), findsNothing);
    });
  }
}
