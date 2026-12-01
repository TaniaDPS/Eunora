import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SessionStorage {
  Future<String?> readToken();

  Future<void> saveToken(String token);

  Future<void> deleteToken();
}

final class SecureSessionStorage implements SessionStorage {
  SecureSessionStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _sessionTokenKey = 'eunora.session_token';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readToken() => _storage.read(key: _sessionTokenKey);

  @override
  Future<void> saveToken(String token) {
    final normalized = token.trim();

    if (normalized.isEmpty) {
      throw ArgumentError.value(
        token,
        'token',
        'El token no puede estar vacío',
      );
    }

    return _storage.write(key: _sessionTokenKey, value: normalized);
  }

  @override
  Future<void> deleteToken() => _storage.delete(key: _sessionTokenKey);
}

/// Implementación para pruebas. Nunca persiste información en el dispositivo.
final class MemorySessionStorage implements SessionStorage {
  String? _token;

  @override
  Future<String?> readToken() async => _token;

  @override
  Future<void> saveToken(String token) async {
    final normalized = token.trim();

    if (normalized.isEmpty) {
      throw ArgumentError.value(
        token,
        'token',
        'El token no puede estar vacío',
      );
    }

    _token = normalized;
  }

  @override
  Future<void> deleteToken() async {
    _token = null;
  }
}
