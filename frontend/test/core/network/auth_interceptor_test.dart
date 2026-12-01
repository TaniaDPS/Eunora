import 'package:eunora/core/network/auth_interceptor.dart';
import 'package:eunora/core/storage/session_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('AuthInterceptor', () {
    test('agrega el token Bearer cuando existe una sesión', () async {
      final storage = MemorySessionStorage();
      await storage.saveToken('session-token');

      final innerClient = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer session-token');

        return http.Response('{}', 200);
      });

      final client = AuthInterceptor(innerClient, storage);

      final response = await client.get(
        Uri.parse('https://example.test/api/v1/sessions/me'),
      );

      expect(response.statusCode, 200);

      client.close();
    });

    test('no agrega Authorization cuando no existe token', () async {
      final storage = MemorySessionStorage();

      final innerClient = MockClient((request) async {
        expect(request.headers.containsKey('Authorization'), isFalse);

        return http.Response('{}', 200);
      });

      final client = AuthInterceptor(innerClient, storage);

      final response = await client.get(
        Uri.parse('https://example.test/api/v1/health'),
      );

      expect(response.statusCode, 200);

      client.close();
    });

    test('no reemplaza un encabezado Authorization existente', () async {
      final storage = MemorySessionStorage();
      await storage.saveToken('session-token');

      final innerClient = MockClient((request) async {
        expect(request.headers['Authorization'], 'Custom existing-token');

        return http.Response('{}', 200);
      });

      final client = AuthInterceptor(innerClient, storage);

      final response = await client.get(
        Uri.parse('https://example.test/api/v1/health'),
        headers: {'Authorization': 'Custom existing-token'},
      );

      expect(response.statusCode, 200);

      client.close();
    });
  });
}
