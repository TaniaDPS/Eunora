import 'package:http/http.dart' as http;

import '../storage/session_storage.dart';

/// Agrega el token de sesión sin exponerlo a páginas ni repositorios.
final class AuthInterceptor extends http.BaseClient {
  AuthInterceptor(this._inner, this._sessionStorage);

  final http.Client _inner;
  final SessionStorage _sessionStorage;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final token = await _sessionStorage.readToken();

    if (token != null &&
        token.isNotEmpty &&
        !request.headers.containsKey('Authorization')) {
      request.headers['Authorization'] = 'Bearer $token';
    }

    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
