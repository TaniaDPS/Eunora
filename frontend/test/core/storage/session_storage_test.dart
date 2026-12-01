import 'package:eunora/core/storage/session_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MemorySessionStorage', () {
    test('inicialmente no contiene token', () async {
      final storage = MemorySessionStorage();

      expect(await storage.readToken(), isNull);
    });

    test('guarda el token sin espacios exteriores', () async {
      final storage = MemorySessionStorage();

      await storage.saveToken('  session-token  ');

      expect(await storage.readToken(), 'session-token');
    });

    test('elimina el token guardado', () async {
      final storage = MemorySessionStorage();

      await storage.saveToken('session-token');
      await storage.deleteToken();

      expect(await storage.readToken(), isNull);
    });

    test('rechaza un token vacío', () async {
      final storage = MemorySessionStorage();

      await expectLater(storage.saveToken('   '), throwsArgumentError);
    });
  });
}
