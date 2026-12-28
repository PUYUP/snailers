import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../config/app_config.dart';
import '../../../routing/router.dart';
import '../presentation/notifications_page.dart' show notificationRoute;
import 'notifications_providers.dart';

/// Push notifications through Firebase Cloud Messaging: this phone's token goes to the
/// server while someone is signed in, and is taken back on sign-out.
///
/// Off (nothing happens) on the web and while the FIREBASE_* build values are empty,
/// so the app runs before Firebase is set up; notifications still show in the app.
///
/// Uses FCM registration tokens (`getToken`, `onTokenRefresh`, `deleteToken`), which the
/// server sends to through FCM HTTP v1. Their replacements (`register`, `onRegistered`)
/// register a Firebase Installation ID instead, which is off by default on Android and
/// iOS and needs a different send target; switch both ends together if that's wanted.
// ignore_for_file: deprecated_member_use
class PushService {
  PushService(this._ref);

  final Ref _ref;
  final _subscriptions = <StreamSubscription<Object?>>[];
  String? _token;
  bool _started = false;

  static FirebaseOptions? get options {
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

  static PlatformEnum get _platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? PlatformEnum.ios : PlatformEnum.android;

  NotificationsClient get _api => _ref.read(notificationsApiProvider);

  /// After sign-in: ask permission, send the token, listen for messages and taps.
  Future<void> start() async {
    final options = PushService.options;
    if (_started || options == null) return;
    _started = true;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
      _subscriptions
        ..add(messaging.onTokenRefresh.listen(_register))
        ..add(FirebaseMessaging.onMessage.listen((_) => _refresh()))
        ..add(FirebaseMessaging.onMessageOpenedApp.listen(_open));
      if (await messaging.getToken() case final token?) await _register(token);
      if (await messaging.getInitialMessage() case final message?) _open(message);
    } on Exception catch (error) {
      debugPrint('Push notifications are off: $error');
      _started = false;
    }
  }

  /// The app speaks another language now: what this phone is sent should as well.
  Future<void> speak() async {
    final token = _token;
    if (token == null) return;
    try {
      await _register(token);
    } on Exception catch (error) {
      debugPrint('Could not tell the language: $error');
    }
  }

  /// Before sign-out (while still signed in): this phone stops receiving pushes.
  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    final token = _token;
    _token = null;
    try {
      if (token != null) {
        await _api.notificationsDevicesUnregisterCreate(body: DeviceTokenRequest(token: token));
      }
      await FirebaseMessaging.instance.deleteToken();
    } on Exception catch (error) {
      debugPrint('Could not take back the push token: $error');
    }
  }

  Future<void> _register(String token) async {
    _token = token;
    await _api.notificationsDevicesCreate(
      body: DeviceRequest(
        token: token,
        platform: _platform,
        // So nothing rings at night.
        utcOffset: DateTime.now().timeZoneOffset.inMinutes,
      ),
    );
  }

  void _refresh() => _ref.read(notificationsActionsProvider).refresh();

  /// A push was tapped: mark it read and open what it is about.
  void _open(RemoteMessage message) {
    final data = message.data;
    String? value(String key) => switch (data[key]) {
      final String text when text.isNotEmpty => text,
      _ => null,
    };
    final type = NotificationTypeEnum.fromJson(value('type') ?? '');
    final route = notificationRoute(
      type: type,
      itemId: value('item_id'),
      // Likes, collects and takedowns are about the reader's own items.
      itemMine: const {'liked', 'collected', 'taken_down'}.contains(value('type')),
      itemPage: value('item_page') != null,
      liveSessionId: value('live_session_id'),
      actorHandle: value('actor_handle'),
    );
    if (value('notification_id') case final id?) {
      unawaited(_ref.read(notificationsActionsProvider).markRead([id]));
    }
    if (route != null) _ref.read(routerProvider).push(route);
  }
}

final pushServiceProvider = Provider<PushService>(PushService.new);
