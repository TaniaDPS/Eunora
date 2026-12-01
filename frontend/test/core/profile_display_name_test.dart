import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/features/auth/auth.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account_access_test.dart' show AccountServer, password;
import 'api_client_test.dart' show MemoryCredentials;
import 'session_recovery_test.dart' show SessionServer;

void main() {
  test(
    'anonymous nickname stays local and is not overwritten on restore',
    () async {
      final server = SessionServer();
      final credentials = MemoryCredentials();
      final sessions = AnonymousSessions(server.transport, credentials);
      await sessions.connect();
      final user = EunoraUserStore(persist: false);
      await user.saveProfileName('Luz', sessions);
      expect(user.displayName, 'Luz');
      expect(server.names, isEmpty);
      final restored = AnonymousSessions(server.transport, credentials);
      expect(await restored.restore(), isTrue);
      await user.refreshProfileName(restored);
      expect(user.displayName, 'Luz');
      expect(server.names, isEmpty);
    },
  );

  test(
    'email registration transfers the chosen nickname and restores it',
    () async {
      final server = AccountServer();
      final credentials = MemoryCredentials();
      final sessions = server.api(credentials).sessions;
      await sessions.connect();
      final user = EunoraUserStore(persist: false);
      await user.saveProfileName('Luz', sessions);
      expect(server.names, isEmpty);
      await sessions.registerAccount(
        'persona@example.org',
        password,
        displayName: user.savedDisplayName,
      );
      expect(server.names[sessions.profileId], 'Luz');
      final restored = server.api(credentials).sessions;
      expect(await restored.restore(), isTrue);
      final nextUser = EunoraUserStore(persist: false);
      await nextUser.refreshProfileName(restored);
      expect(nextUser.displayName, 'Luz');
      await nextUser.saveProfileName('Luz María', restored);
      expect(await sessions.readDisplayName(), 'Luz María');
    },
  );

  test('a different owner cannot receive a pending name update', () async {
    final server = SessionServer();
    final sessions = AnonymousSessions(server.transport, MemoryCredentials());
    await sessions.connect();
    await expectLater(
      sessions.updateDisplayName('Otro', expectedProfileId: 'different-owner'),
      throwsA(isA<SessionRecoveryException>()),
    );
    expect(server.names, isEmpty);
  });

  test(
    'missing registered server name clears the previous local name',
    () async {
      final server = AccountServer();
      final sessions = server.api(MemoryCredentials()).sessions;
      await sessions.registerAccount('persona@example.org', password);
      final user = EunoraUserStore(
        initialDisplayName: 'Anterior',
        persist: false,
      );
      await user.refreshProfileName(sessions);
      expect(user.savedDisplayName, isNull);
    },
  );
}
