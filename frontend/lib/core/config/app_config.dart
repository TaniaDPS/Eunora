/// Configuración obtenida mediante `--dart-define`.
abstract final class AppConfig {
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

  static const apiTimeoutSeconds = int.fromEnvironment(
    'EUNORA_API_TIMEOUT_SECONDS',
    defaultValue: 20,
  );

  static const apiTimeout = Duration(seconds: apiTimeoutSeconds);
}
