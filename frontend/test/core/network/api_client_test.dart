import 'package:eunora/core/network/api_client.dart';
import 'package:eunora/core/network/api_exception.dart';
import 'package:eunora/core/storage/session_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('ApiClient', () {
    test('construye la URL y decodifica una respuesta JSON', () async {
      final innerClient = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://example.test/api/v1/health?details=true',
        );
        expect(request.method, 'GET');
        expect(request.headers['Accept'], 'application/json');

        return http.Response(
          '{"status":"ok"}',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final client = ApiClient.authenticated(
        sessionStorage: MemorySessionStorage(),
        innerClient: innerClient,
        baseUri: Uri.parse('https://example.test/api/v1'),
      );

      final result = await client.get(
        '/health',
        queryParameters: {'details': 'true'},
      );

      expect(result, {'status': 'ok'});

      client.close();
    });

    test('envía cuerpos JSON en solicitudes POST', () async {
      final innerClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.headers['Content-Type'], 'application/json');
        expect(request.body, '{"name":"Eunora"}');

        return http.Response(
          '{"created":true}',
          201,
          headers: {'content-type': 'application/json'},
        );
      });

      final client = ApiClient.authenticated(
        sessionStorage: MemorySessionStorage(),
        innerClient: innerClient,
        baseUri: Uri.parse('https://example.test/api/v1'),
      );

      final result = await client.post('/profiles', body: {'name': 'Eunora'});

      expect(result, {'created': true});

      client.close();
    });

    test('convierte el error del backend en ApiException', () async {
      final innerClient = MockClient((request) async {
        return http.Response(
          '''
          {
            "error": {
              "code": "validation_error",
              "message": "Los datos no son válidos.",
              "details": {
                "field": "name"
              }
            }
          }
          ''',
          422,
          headers: {
            'content-type': 'application/json',
            'x-request-id': 'request-123',
          },
        );
      });

      final client = ApiClient.authenticated(
        sessionStorage: MemorySessionStorage(),
        innerClient: innerClient,
        baseUri: Uri.parse('https://example.test/api/v1'),
      );

      await expectLater(
        client.post('/profiles', body: {'name': ''}),
        throwsA(
          isA<ApiException>()
              .having((error) => error.statusCode, 'statusCode', 422)
              .having((error) => error.code, 'code', 'validation_error')
              .having(
                (error) => error.message,
                'message',
                'Los datos no son válidos.',
              )
              .having((error) => error.requestId, 'requestId', 'request-123'),
        ),
      );

      client.close();
    });

    test('devuelve null para una respuesta 204 vacía', () async {
      final innerClient = MockClient((request) async {
        return http.Response('', 204);
      });

      final client = ApiClient.authenticated(
        sessionStorage: MemorySessionStorage(),
        innerClient: innerClient,
        baseUri: Uri.parse('https://example.test/api/v1'),
      );

      final result = await client.delete('/sessions/me');

      expect(result, isNull);

      client.close();
    });
  });
}
