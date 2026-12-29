import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../config/app_config.dart';
import '../../../core/network/api_providers.dart';
import '../../../core/storage/preferences.dart';
import '../../../core/uuid.dart';
import '../sound_recorder.dart' show soundClockProvider;
import '../../live/application/live_connect_web.dart'
    if (dart.library.io) '../../live/application/live_connect_io.dart';

typedef Said = Map<String, Object?>;

/// What goes over the net between the phones of one person, by way of the server.
abstract interface class Wire {
  /// It ends when the connection does.
  Stream<Object?> get heard;
  int? get closeCode;
  void say(String text);
  Future<void> close();
}

class _NetWire implements Wire {
  _NetWire(this._channel);

  final WebSocketChannel _channel;

  @override
  Stream<Object?> get heard => _channel.stream;
  @override
  int? get closeCode => _channel.closeCode;
  @override
  void say(String text) => _channel.sink.add(text);
  @override
  Future<void> close() => _channel.sink.close();
}

final wireProvider = Provider<Future<Wire> Function(Uri address)>(
  (_) => (address) async {
    final channel = connectLive(address);
    await channel.ready;
    return _NetWire(channel);
  },
);

/// What this phone is called among the others of the same person.
final phoneIdProvider = Provider<String>((ref) {
  const key = 'sound.phone';
  final kept = ref.watch(preferencesProvider);
  if (kept?.getString(key) case final id?) return id;
  final id = newUuid();
  unawaited(kept?.setString(key, id));
  return id;
});

/// The line to the other phone. It's kept open for as long as it's needed: when it breaks it
/// comes back by itself, and [onLinked] says so each time.
class RoomLine {
  RoomLine(this._ref, {required this.onHeard, required this.onLinked, this.onLost, this.room}) {
    unawaited(_connect());
  }

  final Ref _ref;

  /// The one this phone listens for: the server says what it missed.
  final String? room;
  final void Function(Said message) onHeard;
  final VoidCallback onLinked;
  final VoidCallback? onLost;

  Wire? _wire;
  StreamSubscription<Object?>? _hears;
  Timer? _retry;
  int _attempts = 0;
  bool _closed = false;
  bool _linked = false;

  /// Milliseconds the clock of the server is ahead of this phone's: two phones are seconds
  /// apart, and a pen on paper is heard to the tenth.
  int ahead = 0;
  final _asked = <({int trip, int ahead})>[];
  static const _asks = 5;

  static const _unauthorized = 4401;

  bool get isLinked => _linked;

  int get _now => _ref.read(soundClockProvider)().millisecondsSinceEpoch;

  static Uri address(String token, String phone, String? room) {
    final api = Uri.parse(AppConfig.apiBaseUrl);
    return api.replace(
      scheme: api.scheme == 'https' ? 'wss' : 'ws',
      path: '/ws/sound/',
      queryParameters: {'token': token, 'device': phone, 'room': ?room},
    );
  }

  Future<void> _connect() async {
    if (_closed) return;
    try {
      final tokens = await _ref.read(tokenStorageProvider).read();
      if (tokens == null || _closed) return;
      final wire = await _ref.read(wireProvider)(
        address(tokens.access, _ref.read(phoneIdProvider), room),
      );
      if (_closed) return await wire.close();
      _wire = wire;
      _hears = wire.heard.listen(
        _heard,
        onDone: () => _lost(wire.closeCode),
        onError: (Object _) => _lost(null),
      );
      _asked.clear();
      _askTime();
    } on Object catch (error) {
      debugPrint('Two phones: $error');
      _lost(null);
    }
  }

  void _askTime() => send({'type': 'clock', 'sent': _now});

  void _heard(Object? raw) {
    if (_closed || raw is! String) return;
    final message = jsonDecode(raw);
    if (message is! Map) return;
    if (message case {'type': 'clock', 'sent': final int sent, 'now': final int now}) {
      final here = _now;
      _asked.add((trip: here - sent, ahead: now - (sent + here) ~/ 2));
      if (_asked.length < _asks) return _askTime();
      if (_linked) return;
      // The quickest answer says it best.
      ahead = _asked.reduce((a, b) => b.trip < a.trip ? b : a).ahead;
      _attempts = 0;
      _linked = true;
      onLinked();
      return;
    }
    onHeard(message.cast());
  }

  void send(Said message) => _wire?.say(jsonEncode(message));

  /// To the other phone. What's said while there's no line is lost.
  void say(Said say) => send({'type': 'say', 'say': say});

  void _lost(int? code) {
    unawaited(_hears?.cancel());
    _hears = null;
    _wire = null;
    final was = _linked;
    _linked = false;
    if (_closed) return;
    if (was) onLost?.call();
    if (code == _unauthorized) {
      // Any question to the server renews what this phone signs in with.
      _ref.read(snailogApiProvider).sound.soundRoomRetrieve().ignore();
    }
    final wait = math.min<int>(20, 1 << math.min<int>(_attempts++, 5));
    _retry = Timer(Duration(seconds: wait), _connect);
  }

  /// Someone looks at the app again: not at its own next try, but now.
  void now() {
    if (_closed || _wire != null || !(_retry?.isActive ?? false)) return;
    _retry?.cancel();
    _attempts = 0;
    unawaited(_connect());
  }

  void close() {
    _closed = true;
    _linked = false;
    _retry?.cancel();
    unawaited(_hears?.cancel());
    unawaited(_wire?.close());
    _wire = null;
  }
}
