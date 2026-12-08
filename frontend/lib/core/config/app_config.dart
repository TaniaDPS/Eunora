/// Configuración obtenida mediante `--dart-define`.
abstract final class AppConfig {
  /// Enables local defense demonstrations only in explicitly opted-in builds.
  static const defenseMode = bool.fromEnvironment(
    'EUNORA_DEFENSE_MODE',
    defaultValue: false,
  );

  static const privacyNoticeVersion = String.fromEnvironment(
    'EUNORA_PRIVACY_NOTICE_VERSION',
    defaultValue: 'privacy-v1',
  );
  static const timeZone = String.fromEnvironment(
    'EUNORA_TIME_ZONE',
    defaultValue: 'America/Santiago',
  );
  static const dataMode = String.fromEnvironment(
    'EUNORA_DATA_MODE',
    defaultValue: 'api',
  );

  static const apiBaseUrl = String.fromEnvironment(
    'EUNORA_API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8000/api/v1',
  );

  /// OAuth Web client ID used as the audience of Google identity tokens.
  static const googleClientId = String.fromEnvironment(
    'EUNORA_GOOGLE_CLIENT_ID',
    defaultValue: '764120222148-tq18ijsorjutavd597e3qld3pfdegfov.apps.googleusercontent.com',
  );

  static const apiTimeoutSeconds = int.fromEnvironment(
    'EUNORA_API_TIMEOUT_SECONDS',
    defaultValue: 20,
  );

  static const apiTimeout = Duration(seconds: apiTimeoutSeconds);
}
