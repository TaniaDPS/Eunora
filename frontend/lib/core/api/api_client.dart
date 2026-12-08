import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show parseHttpDate;
import 'package:shared_preferences/shared_preferences.dart';

part 'anonymous_sessions.dart';
part 'durable_operations.dart';

typedef Json = Map<String, dynamic>;

String newClientId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String newSessionToken() {
  final random = Random.secure();
  return 'bd_${base64Url.encode(List.generate(32, (_) => random.nextInt(256))).replaceAll('=', '')}';
}

class ApiException implements Exception {
  const ApiException(this.status, this.message, {this.retryAfter, this.code});
  final String? code;
  final int? status;
  final String message;
  final Duration? retryAfter;
  @override
  String toString() => message;
}

abstract class CredentialStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

class ApiTransport {
  ApiTransport({required String baseUrl, http.Client? client})
    : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
      client = client ?? http.Client();
  final String baseUrl;
  final http.Client client;

  Future<dynamic> send(
    String method,
    String path, {
    Json? body,
    String? token,
    String? ifMatch,
    String? deletionKey,
  }) async {
    final request = http.Request(method, Uri.parse('$baseUrl/$path'));
    request.headers['Accept'] = 'application/json';
    if (method == 'GET' &&
        (path.startsWith('interventions') ||
            path == 'profiles/me/intervention-preferences')) {
      request.headers['Cache-Control'] = 'no-store';
    }
    if (ifMatch != null) request.headers['If-Match'] = '"$ifMatch"';
    if (deletionKey != null) request.headers['X-Deletion-Key'] = deletionKey;
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    http.Response response;
    try {
      response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ApiException(
        null,
        'El servidor tardó demasiado. Intenta nuevamente.',
      );
    } on http.ClientException {
      throw const ApiException(
        null,
        'No pudimos conectar con el servidor. Revisa tu conexión.',
      );
    }
    final dynamic data;
    try {
      data = response.body.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw ApiException(
        response.statusCode,
        'El servidor devolvió una respuesta no válida.',
        retryAfter: _retryAfter(response.headers['retry-after']),
      );
    }
    if (response.statusCode >= 400) {
      final authError = data is Map ? data['error'] : null;
      final code = authError is Map ? authError['code'] : null;
      final habitCompletion = RegExp(r'^habits/[^/]+/completions(?:/[^/?]+)?$')
          .hasMatch(path);
      if (habitCompletion && response.statusCode == 422) {
        final futureDate =
            authError is Map &&
            authError['message'] ==
                "completed_on must not be in the habit's local future";
        if (kDebugMode) {
          // Do not log identifiers, tokens, labels or full response bodies.
          final details = authError is Map ? authError['details'] : null;
          final fields = details is List
              ? details
                    .whereType<Map>()
                    .map((detail) => '${detail['location']}: ${detail['type']}')
                    .join(', ')
              : '';
          debugPrint(
            '[Eunora] $method habit completion HTTP 422; '
            'code=$code; futureDate=$futureDate; '
            'date=${body?['completed_on'] ?? path.split('/').last}; '
            'fields=$fields; request_id=${response.headers['x-request-id']}',
          );
        }
        throw ApiException(
          422,
          futureDate
              ? 'Todavía no puedes completar un hábito de un día futuro.'
              : 'El servidor rechazó el cumplimiento del hábito. Revisa la fecha e intenta nuevamente.',
          code: futureDate ? 'habit_future_date' : 'habit_completion_invalid',
        );
      }
      if ((path == 'auth/login' && response.statusCode == 401) ||
          (path == 'auth/password-reset/request' &&
              (response.statusCode == 409 || response.statusCode == 503))) {
        final message = switch (code) {
          'account_not_found' => 'Este correo no está registrado.',
          'incorrect_password' => 'La contraseña es incorrecta.',
          'account_uses_google' =>
            'Esta cuenta utiliza Google. Inicia sesión con Google.',
          'email_not_verified' => 'Tu correo no está verificado. Inicia sesión y verifícalo desde Cuenta y acceso.',
          'email_unavailable' =>
            'No pudimos enviar el correo. Intenta más tarde.',
          _ => null,
        };
        if (message != null && code is String) {
          throw ApiException(response.statusCode, message, code: code);
        }
      }
      if (response.statusCode == 401) {
        throw const ApiException(
          401,
          'La sesión ya no está disponible. Vuelve a iniciar sesión.',
        );
      }
      throw ApiException(
        response.statusCode,
        'No pudimos completar la operación (${response.statusCode}).',
        code:
            method == 'POST' &&
                path == 'interventions/requested' &&
                code is String
            ? code
            : path.startsWith('wellbeing-check-ins/') &&
                  code == 'wellbeing_consent_required'
            ? 'wellbeing_consent_required'
            : null,
        retryAfter: _retryAfter(response.headers['retry-after']),
      );
    }
    return data;
  }

  Duration? _retryAfter(String? value) {
    if (value == null) return null;
    final seconds = int.tryParse(value.trim());
    if (seconds != null) return Duration(seconds: seconds < 0 ? 0 : seconds);
    try {
      final wait = parseHttpDate(value).difference(DateTime.now().toUtc());
      return wait.isNegative ? Duration.zero : wait;
    } on FormatException {
      return null;
    }
  }
}

class ApiClient {
  ApiClient(this.transport, this.sessions);
  final ApiTransport transport;
  final AnonymousSessions sessions;
  DurableOperations? operations;
  String? get operationOwner {
    final value = Zone.current[_operationZone];
    return value is _OperationExecution &&
            value.active &&
            identical(value.queue.api, this)
        ? value.owner
        : null;
  }

  void productChanged(void Function() action) =>
      runZoned(action, zoneValues: {_operationZone: null});
  // P-15: cancel stale local alarms before a scheduling/authorization mutation.
  Future<void> Function()? beforeReminderWrite;
  void Function({required bool success, required bool mutation})?
  afterReminderWrite;

  Future<dynamic> request(
    String method,
    String path, {
    Json? body,
    String? expectedProfileId,
  }) async {
    final execution = Zone.current[_operationZone];
    if (execution is _OperationExecution &&
        execution.active &&
        identical(execution.queue.api, this)) {
      return execution.request(method, path, body, expectedProfileId);
    }
    if (method == 'DELETE' && path == 'profiles/me') await operations?.stop();
    return _requestNetwork(
      method,
      path,
      body: body,
      expectedProfileId: expectedProfileId,
    );
  }

  Future<dynamic> _requestNetwork(
    String method,
    String path, {
    Json? body,
    String? expectedProfileId,
    String? ifMatch,
  }) async {
    final resource = path.split('/').first.split('?').first;
    final reminderWrite =
        method != 'GET' &&
        {
          'agenda',
          'habits',
          'goals',
          'focus-sessions',
          'interventions',
          'profiles',
          'privacy',
          'guiding-intentions',
          'intentions',
        }.contains(resource) &&
        path != 'support/context';
    var isSuccess = false;
    try {
      if (reminderWrite) {
        await runZoned(
          () => beforeReminderWrite?.call(),
          zoneValues: {_operationZone: null},
        );
      }
      final token = await sessions.connect();
      final requestOwner = sessions.profileId;
      if (expectedProfileId != null &&
          sessions.profileId != expectedProfileId) {
        throw const SessionRecoveryException(
          'El perfil cambió; conservamos el envío en su sesión original.',
        );
      }
      final result = await transport.send(
        method,
        path,
        body: body,
        token: token,
        ifMatch: ifMatch,
      );
      isSuccess = true;
      if (operations != null && requestOwner != null) {
        await operations!.rememberVersions(requestOwner, method, path, result);
      }
      return result;
    } on ApiException catch (error) {
      if (error.status == 401) sessions.invalidate();
      rethrow;
    } finally {
      if (reminderWrite || (method == 'POST' && resource == 'usage-metrics')) {
        productChanged(
          () => afterReminderWrite?.call(
            success: isSuccess,
            mutation: reminderWrite,
          ),
        );
      }
    }
  }

  Future<List<Json>> list(String path) async {
    final result = <Json>[];
    var offset = 0;
    while (true) {
      final separator = path.contains('?') ? '&' : '?';
      final page = (await request(
        'GET',
        '$path${separator}limit=100&offset=$offset',
      ) as List).cast<Json>();
      result.addAll(page);
      if (page.length < 100) return result;
      offset += page.length;
    }
  }
}
