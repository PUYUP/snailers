import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/app_config.dart';

/// What a push says, for the app.
typedef PushData = Map<String, dynamic>;

/// One that comes while the app is looked at, with its words for who reads it.
typedef PushHere = ({PushData data, String words});

/// Firebase Cloud Messaging on this phone.
///
/// Uses FCM registration tokens (`getToken`, `onTokenRefresh`, `deleteToken`), which the
/// server sends to through FCM HTTP v1. Their replacements (`register`, `onRegistered`)
/// register a Firebase Installation ID instead, which is off by default on Android and
/// iOS and needs a different send target; switch both ends together if that's wanted.
// ignore_for_file: deprecated_member_use
class PushLine {
  const PushLine(this._options);

  final FirebaseOptions _options;

  static FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  Future<void> open() async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: _options);
  }

  /// Asks whether the phone may ring, if it wasn't asked before; and whether it may.
  Future<bool> ask() async {
    final said = await _messaging.requestPermission();
    await _messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    return _yes(said);
  }

  /// Whether it may, without asking.
  Future<bool> mayRing() async => _yes(await _messaging.getNotificationSettings());

  static bool _yes(NotificationSettings said) => switch (said.authorizationStatus) {
    AuthorizationStatus.authorized || AuthorizationStatus.provisional => true,
    AuthorizationStatus.denied ||
    AuthorizationStatus.deniedPermanently ||
    AuthorizationStatus.notDetermined => false,
  };

  Future<String?> token() => _messaging.getToken();
  Stream<String> get tokens => _messaging.onTokenRefresh;

  /// No push gets here any more.
  Future<void> forget() => _messaging.deleteToken();

  /// Those that come while the app is looked at.
  Stream<PushHere> get arrived => FirebaseMessaging.onMessage.map(
    (message) => (
      data: message.data,
      words: [?message.notification?.title, ?message.notification?.body].join('\n'),
    ),
  );
  Stream<PushData> get tapped =>
      FirebaseMessaging.onMessageOpenedApp.map((message) => message.data);

  /// The one that was tapped to open the app; told once.
  Future<PushData?> first() async => (await _messaging.getInitialMessage())?.data;
}

FirebaseOptions? _optionsHere() {
  if (kIsWeb || AppConfig.firebaseProjectId.isEmpty || AppConfig.firebaseSenderId.isEmpty) {
    return null;
  }
  final (apiKey, appId) = switch (defaultTargetPlatform) {
    TargetPlatform.android => (AppConfig.firebaseAndroidApiKey, AppConfig.firebaseAndroidAppId),
    TargetPlatform.iOS => (AppConfig.firebaseIosApiKey, AppConfig.firebaseIosAppId),
    _ => ('', ''),
  };
  if (apiKey.isEmpty || appId.isEmpty) return null;
  return FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: AppConfig.firebaseSenderId,
    projectId: AppConfig.firebaseProjectId,
  );
}

/// Null on the web and while the FIREBASE_* build values are empty, so the app runs before
/// Firebase is set up; notifications still show in the app.
final pushLineProvider = Provider<PushLine?>(
  (_) => switch (_optionsHere()) {
    null => null,
    final options => PushLine(options),
  },
);
