import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/phone.dart';
import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../ui/say.dart';
import '../../sound/two/second_phone.dart';
import '../presentation/notifications_page.dart' show notificationRoute;
import 'notifications_providers.dart';
import 'push_line.dart';

/// Push notifications: this phone's token goes to the server while someone is signed in, and
/// is taken back on sign-out. Without a [PushLine] nothing happens.
///
/// What doesn't work now, like with a bad connection, is put right the next time the app is
/// looked at.
class PushService {
  PushService(this._ref);

  final Ref _ref;
  final _subscriptions = <StreamSubscription<Object?>>[];
  bool _started = false;
  String? _token;

  /// What this phone gets its news by, once that's known.
  String? get token => _token;

  /// When the server last heard of this phone.
  DateTime? _told;

  /// It's told again after this: the clock may be another one by now, and who was here isn't
  /// called back.
  static const _tellsEvery = Duration(hours: 6);

  PushLine? get _line => _ref.read(pushLineProvider);
  NotificationsClient get _api => _ref.read(notificationsApiProvider);

  /// After sign-in, and each time the app is looked at again.
  Future<void> start() async {
    final line = _line;
    if (line == null) return;
    if (_started) return _tell();
    _started = true;
    try {
      await line.open();
    } on Object catch (error) {
      debugPrint('Push notifications are off: $error');
      _started = false;
      return;
    }
    if (!_started) return;
    _subscriptions
      ..add(line.tokens.listen(_keep))
      ..add(line.arrived.listen(_hear))
      ..add(line.tapped.listen(_open));
    // What was tapped comes first, however long the rest takes.
    await _tryTo(() async {
      if (await line.first() case final push? when _started) _open(push);
    });
    await _tryTo(_kinds); // before anything comes in at one of them
    await _tryTo(line.ask);
    await _tell();
  }

  /// Where news comes in on an Android phone: the server says which of them each is for
  /// (`push.py`). What the phone's owner chooses for one there stays, whatever is said here.
  Future<void> _kinds() => _ref.read(phoneProvider).newsKinds([
    (id: 'moments', name: tr('Reminders and live'), loud: true),
    (id: 'comments', name: tr('Comments and replies'), loud: true),
    (id: 'news', name: tr('Other news'), loud: false),
  ]);

  /// An Android phone shows nothing itself while the app is open. The rest is in the inbox by
  /// then; "Time to write" is nowhere else.
  void _hear(PushHere push) {
    if (push.data['type'] == 'microphone') return _listen();
    _ref.read(notificationsActionsProvider).refresh();
    if (push.data['type'] != 'time_to_write' || push.words.isEmpty) return;
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final page = _ref.read(routerProvider).routerDelegate.navigatorKey.currentState;
    if (page?.overlay case final overlay?) sayOver(overlay, push.words);
  }

  /// Another phone of theirs asks for this one as its microphone.
  void _listen() => unawaited(_ref.read(secondPhoneProvider.notifier).look(asked: true));

  /// The app speaks another language now: what this phone is sent should as well.
  Future<void> speak() async {
    if (_started) await _tryTo(_kinds);
    if (_token == null) return;
    _told = null;
    await _tell();
  }

  /// This phone stops receiving pushes: before sign-out, or when the session is [over]
  /// already and the server doesn't listen to us.
  Future<void> stop({bool over = false}) async {
    if (!_started) return;
    _started = false;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    final token = _token;
    _token = _told = null;
    // Either of them will do. Nobody has to wait long for them.
    await Future.wait([
      if (token != null && !over)
        _tryTo(
          () => _api
              .notificationsDevicesUnregisterCreate(body: DeviceTokenRequest(token: token))
              .timeout(_patience),
        ),
      _tryTo(() => _line!.forget().timeout(_patience)),
    ]);
  }

  static const _patience = Duration(seconds: 6);

  static Future<void> _tryTo(Future<void> Function() work) async {
    try {
      await work();
    } on Object catch (error) {
      debugPrint('Push notifications: $error');
    }
  }

  Future<void> _keep(String token) {
    _token = token;
    _told = null;
    return _tell();
  }

  Future<void> _tell() => _tryTo(() async {
    if (_told case final at? when DateTime.now().difference(at) < _tellsEvery) return;
    final token = _token ??= await _line!.token();
    if (token == null || !_started) return;
    await _api.notificationsDevicesCreate(
      body: DeviceRequest(
        token: token,
        platform: defaultTargetPlatform == TargetPlatform.iOS
            ? PlatformEnum.ios
            : PlatformEnum.android,
        // So nothing rings at night.
        utcOffset: DateTime.now().timeZoneOffset.inMinutes,
        // "Time to write" goes by its clock, wherever it goes.
        zone: await _ref.read(phoneProvider).zone(),
        // This app knows what those are, and has a switch for them.
        reminds: true,
      ),
    );
    if (_token == token) _told = DateTime.now();
  });

  /// A push was tapped: mark it read and open what it is about.
  void _open(PushData data) {
    if (data['type'] == 'microphone') return _listen();
    String? value(String key) => switch (data[key]) {
      final String text when text.isNotEmpty => text,
      _ => null,
    };
    final route = notificationRoute(
      type: NotificationTypeEnum.fromJson(value('type') ?? ''),
      itemId: value('item_id'),
      // Likes, collects and takedowns are about the reader's own items; one with a comment is
      // about that.
      itemMine:
          value('comment_id') == null &&
          const {'liked', 'collected', 'taken_down'}.contains(value('type')),
      itemPage: value('item_page') != null,
      commentId: value('comment_id'),
      liveSessionId: value('live_session_id'),
      actorHandle: value('actor_handle'),
      month: value('month'),
      tag: value('tag'),
    );
    if (value('notification_id') case final id?) {
      _ref.read(notificationsActionsProvider).markRead([id]).ignore();
    }
    if (route != null) unawaited(_ref.read(routerProvider).push(route));
  }
}

final pushServiceProvider = Provider<PushService>(PushService.new);
