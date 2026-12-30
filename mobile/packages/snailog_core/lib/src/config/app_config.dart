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

  // Push notifications (Firebase Cloud Messaging). Empty: push is off and notifications
  // only show in the app. Values come from the Firebase console (Project settings).
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const firebaseSenderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const firebaseAndroidApiKey = String.fromEnvironment('FIREBASE_ANDROID_API_KEY');
  static const firebaseAndroidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
  static const firebaseIosApiKey = String.fromEnvironment('FIREBASE_IOS_API_KEY');
  static const firebaseIosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');

  /// Continue with Google: the "Web application" OAuth client ID, the same as the server's
  /// `GOOGLE_CLIENT_ID`. Empty: the button isn't there.
  static const googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');

  /// Where errors are reported (Sentry). Empty: nowhere.
  static const sentryDsn = String.fromEnvironment('SENTRY_DSN');

  // Buying snailog PRO (RevenueCat, the public key of each app). Empty: it can't be bought.
  static const revenueCatAndroidKey = String.fromEnvironment('REVENUECAT_ANDROID_KEY');
  static const revenueCatIosKey = String.fromEnvironment('REVENUECAT_IOS_KEY');

  /// The journal canvas, while it's being tried out: books with pages to decorate, kept on
  /// this device. Off in what goes to the store.
  static const journalCanvas = bool.fromEnvironment('JOURNAL_CANVAS');

  /// How long the canvas takes to draw is written to the log.
  static const canvasTimings = bool.fromEnvironment('CANVAS_TIMINGS');

  /// Recording a video of a live session, while it's being tried out on a phone.
  static const videoTrial = bool.fromEnvironment('VIDEO_TRIAL');
}
