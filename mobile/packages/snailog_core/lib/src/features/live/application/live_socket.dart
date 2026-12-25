import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart' show StickerEnum, StickerEnumValue;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../config/app_config.dart';
import '../../../core/network/api_providers.dart';
import '../../../ui/stickers.dart' show knownSticker;
import 'live_providers.dart';

/// The WebSocket address of a live session, signed in with [accessToken].
Uri liveSocketUri(String sessionId, String accessToken) {
  final api = Uri.parse(AppConfig.apiBaseUrl);
  return api.replace(
    scheme: api.scheme == 'https' ? 'wss' : 'ws',
    path: '/ws/live/$sessionId/',
    queryParameters: {'token': accessToken},
  );
}

/// A session's socket while its page is open: how many people are watching, and a
/// reload of the session whenever the server says something changed. Reconnects with
/// growing pauses; a rejected token is refreshed through the API first.
class LiveSocket extends Notifier<int?> {
  LiveSocket(this.sessionId);

  final String sessionId;

  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _subscription;
  Timer? _retry;
  int _attempts = 0;
  bool _closed = false;
  final _stickers = StreamController<StickerEnumValue>.broadcast();

  /// Those people send while it's live, as they come.
  Stream<StickerEnumValue> get stickers => _stickers.stream;

  static const _unauthorized = 4401;
  static const _notFound = 4404;

  /// Watching now (null until the socket says).
  @override
  int? build() {
    _closed = false;
    ref.onDispose(_close);
    unawaited(_connect());
    return null;
  }

  Future<void> _connect() async {
    if (_closed) return;
    final tokens = await ref.read(tokenStorageProvider).read();
    if (tokens == null || _closed) return;
    try {
      final channel = WebSocketChannel.connect(liveSocketUri(sessionId, tokens.access));
      _channel = channel;
      await channel.ready;
      if (_closed) {
        await channel.sink.close();
        return;
      }
      _subscription = channel.stream.listen(
        _received,
        onDone: () => _lost(channel.closeCode),
        onError: (Object _) => _lost(null),
      );
    } on Object catch (error) {
      debugPrint('Live socket: $error');
      _lost(null);
    }
  }

  void _received(Object? raw) {
    _attempts = 0;
    final message = switch (raw) {
      final String text => jsonDecode(text),
      _ => null,
    };
    if (message is! Map) return;
    if (message['watchers'] case final int count) state = count;
    if (message case {'type': 'sticker', 'sticker': final String sticker}) {
      if (knownSticker(StickerEnum.fromJson(sticker)) case final known?) _stickers.add(known);
    }
    if (message['type'] case 'changed' || 'ended') {
      ref.invalidate(liveSessionProvider(sessionId));
    }
  }

  void _lost(int? code) {
    unawaited(_subscription?.cancel());
    _subscription = null;
    _channel = null;
    if (_closed || code == _notFound) return;
    if (code == _unauthorized) {
      // An expired access token: reloading the session over the API refreshes it.
      ref.invalidate(liveSessionProvider(sessionId));
    }
    final wait = Duration(seconds: math.min(30, 1 << math.min(_attempts, 5)));
    _attempts++;
    _retry = Timer(wait, _connect);
  }

  void _close() {
    _closed = true;
    _retry?.cancel();
    unawaited(_subscription?.cancel());
    unawaited(_channel?.sink.close());
  }
}

final liveSocketProvider = NotifierProvider.autoDispose.family<LiveSocket, int?, String>(
  LiveSocket.new,
);
