/// Build-time configuration.
///
/// Values are injected per environment with
/// `flutter run --dart-define-from-file=env/dev.json` (see env/*.example.json),
/// so no URLs are hard-coded and one codebase builds every flavor.
abstract final class AppConfig {
  static const environment = String.fromEnvironment('APP_ENV', defaultValue: 'dev');

  /// Backend origin, without trailing slash. Generated clients add `/api/v1/...`
  /// and `/_allauth/app/v1/...` themselves.
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8000',
  );

  static const connectTimeout = Duration(seconds: 10);
  static const receiveTimeout = Duration(seconds: 30);

  static bool get isProduction => environment == 'prod';
}
