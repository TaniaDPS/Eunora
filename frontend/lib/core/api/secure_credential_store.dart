import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';

class SecureCredentialStore implements CredentialStore {
  SecureCredentialStore({
    required String apiBaseUrl,
    FlutterSecureStorage? storage,
  }) : _key = 'eunora.session.${Uri.encodeComponent(apiBaseUrl)}',
       _storage = storage ?? const FlutterSecureStorage();
  final String _key;
  final FlutterSecureStorage _storage;
  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
  @override
  Future<void> delete() => _storage.delete(key: _key);
}
