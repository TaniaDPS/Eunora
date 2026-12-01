import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../storage/session_storage.dart';
import 'api_exception.dart';
import 'auth_interceptor.dart';

final class ApiClient {
  ApiClient._(this._baseUri, this._client, this._timeout);

  factory ApiClient.authenticated({
    required SessionStorage sessionStorage,
    http.Client? innerClient,
    Uri? baseUri,
    Duration timeout = AppConfig.apiTimeout,
  }) {
    final client = innerClient ?? http.Client();

    return ApiClient._(
      baseUri ?? Uri.parse(AppConfig.apiBaseUrl),
      AuthInterceptor(client, sessionStorage),
      timeout,
    );
  }

  final Uri _baseUri;
  final http.Client _client;
  final Duration _timeout;

  Future<Object?> get(String path, {Map<String, String>? queryParameters}) {
    return _send('GET', path, queryParameters: queryParameters);
  }

  Future<Object?> post(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
  }) {
    return _send('POST', path, body: body, queryParameters: queryParameters);
  }

  Future<Object?> put(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
  }) {
    return _send('PUT', path, body: body, queryParameters: queryParameters);
  }

  Future<Object?> patch(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
  }) {
    return _send('PATCH', path, body: body, queryParameters: queryParameters);
  }

  Future<Object?> delete(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
  }) {
    return _send('DELETE', path, body: body, queryParameters: queryParameters);
  }

  Future<Object?> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
  }) async {
    final request = http.Request(method, _buildUri(path, queryParameters));

    request.headers['Accept'] = 'application/json';

    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    try {
      final streamedResponse = await _client.send(request).timeout(_timeout);

      final response = await http.Response.fromStream(streamedResponse);

      return _decode(response);
    } on TimeoutException {
      throw const ApiException(
        code: 'request_timeout',
        message: 'La solicitud tardó demasiado en responder.',
      );
    } on http.ClientException catch (error) {
      throw ApiException(
        code: 'network_error',
        message: 'No fue posible conectar con el servidor.',
        details: error.message,
      );
    }
  }

  Uri _buildUri(String path, Map<String, String>? queryParameters) {
    final basePath = _baseUri.path.endsWith('/')
        ? _baseUri.path
        : '${_baseUri.path}/';

    final relativePath = path.startsWith('/') ? path.substring(1) : path;

    return _baseUri.replace(
      path: '$basePath$relativePath',
      queryParameters: queryParameters == null || queryParameters.isEmpty
          ? null
          : queryParameters,
    );
  }

  Object? _decode(http.Response response) {
    final body = response.body.trim();

    Object? decoded;

    if (body.isNotEmpty) {
      try {
        decoded = jsonDecode(body);
      } on FormatException {
        decoded = body;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    var code = 'http_error';
    var message = 'La solicitud no pudo completarse.';
    Object? details;

    if (decoded case {'error': final Object? rawError}) {
      if (rawError is Map<String, dynamic>) {
        code = rawError['code']?.toString() ?? code;
        message = rawError['message']?.toString() ?? message;
        details = rawError['details'];
      }
    }

    throw ApiException(
      statusCode: response.statusCode,
      code: code,
      message: message,
      details: details,
      requestId: response.headers['x-request-id'],
    );
  }

  void close() => _client.close();
}
