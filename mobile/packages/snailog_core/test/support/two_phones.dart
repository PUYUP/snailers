import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart' show SnailogApiV1;
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/sound/microphone.dart';
import 'package:snailog_core/src/features/sound/sound_recorder.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sounds.dart';
import 'package:snailog_core/src/features/sound/two/arrivals.dart';
import 'package:snailog_core/src/features/sound/two/room_line.dart';

import 'fake_sound.dart';

/// The server, as far as two phones of one person need it: the room, what they tell each other,
/// and the recordings on their way.
class Hub implements HttpClientAdapter {
  final wires = <HubWire>[];
  Map<String, Object?>? room;
  final wants = <String, String>{};
  final handovers = <String, Map<String, Object?>>{};
  final taken = <String>{};
  final files = <String, Uint8List>{};

  /// Phones without a connection.
  final offline = <String>{};

  Future<Wire> connect(String phone, Uri address) async {
    if (offline.contains(phone)) throw const SocketException('offline');
    final wire = HubWire(this, phone);
    wires.add(wire);
    wire.hear({'type': 'room', 'room': room});
    if (wants[address.queryParameters['room']] case final want?) {
      wire.hear({'type': 'want', 'room': address.queryParameters['room'], 'want': want});
    }
    return wire;
  }

  void cut(String phone) {
    offline.add(phone);
    for (final wire in [...wires.where((one) => one.phone == phone)]) {
      wire.drop();
    }
  }

  void tell(Map<String, Object?> message, {HubWire? but}) {
    for (final wire in [...wires]) {
      if (wire != but) wire.hear(message);
    }
  }

  void said(HubWire from, Map<String, Object?> message) {
    switch (message) {
      case {'type': 'clock', 'sent': final int sent}:
        final now = DateTime.now().millisecondsSinceEpoch;
        from.hear({'type': 'clock', 'sent': sent, 'now': now});
      case {'type': 'open', 'room': final Map<String, Object?> asked}:
        room = {
          'id': asked['id'],
          'title': asked['title'],
          'ahead': asked['ahead'],
          'device': from.phone,
        };
        tell({'type': 'room', 'room': room}, but: from);
      case {'type': 'close'}:
        room = null;
      case {'type': 'want', 'room': final String id, 'want': final String want}:
        wants[id] = want;
        tell(message, but: from);
      case {'type': 'say', 'say': final Object? say}:
        tell({'type': 'said', 'from': from.phone, 'say': say}, but: from);
    }
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    if (offline.contains(options.extra['phone'])) {
      throw DioException.connectionError(requestOptions: options, reason: 'offline');
    }
    final bytes = BytesBuilder();
    await body?.forEach(bytes.add);
    final path = options.uri.path;
    if (path.startsWith('/files/')) {
      if (options.method == 'PUT') {
        files[path] = bytes.takeBytes();
        return ResponseBody.fromString('', 200);
      }
      return ResponseBody.fromBytes(files[path]!, 200);
    }
    ResponseBody say(Object? json, [int status = 200]) => ResponseBody.fromString(
      json == null ? '' : jsonEncode(json),
      status,
      headers: {
        'content-type': ['application/json'],
      },
    );
    Map<String, Object?> sent() => (jsonDecode(utf8.decode(bytes.takeBytes())) as Map).cast();
    final key = path.split('/').where((part) => part.isNotEmpty).last;
    switch ((options.method, path)) {
      case (_, '/api/v1/sound/room/'):
        return say({
          'rooms': [?room],
        });
      case ('POST', '/api/v1/sound/handovers/'):
        final id = sent()['id'];
        return handovers.containsKey(id)
            ? say({'url': null, 'token': null}, 201)
            : say({'url': 'http://x/files/$id', 'token': id}, 201);
      case ('POST', '/api/v1/sound/handovers/kept/'):
        final about = sent();
        final id = about.remove('token')! as String;
        handovers[id] = {
          'id': id,
          ...about,
          'size': files['/files/$id']!.length,
          'url': 'http://x/files/$id',
          'taken': false,
        };
        tell({'type': 'handed', 'room': about['room']});
        return say(null, 204);
      case ('GET', '/api/v1/sound/handovers/'):
        final rooms = options.uri.queryParameters['rooms']!.split(',');
        return say({
          'handovers': [
            for (final one in handovers.values)
              if (rooms.contains(one['room']) && !taken.contains(one['id'])) one,
          ],
          'more': false,
        });
      case ('DELETE', _):
        taken.add(key);
        files.remove('/files/$key');
        tell({'type': 'taken', 'id': key});
        return say(null, 204);
      case ('GET', _):
        final one = handovers[key];
        return one == null
            ? say({'detail': 'Not found.'}, 404)
            : say({...one, 'url': null, 'taken': taken.contains(key)});
    }
    return say(null, 404);
  }

  @override
  void close({bool force = false}) {}
}

class HubWire implements Wire {
  HubWire(this._hub, this.phone);

  final Hub _hub;
  final String phone;
  final _heard = StreamController<Object?>();

  void hear(Map<String, Object?> message) =>
      _heard.isClosed ? null : _heard.add(jsonEncode(message));

  void drop() {
    _hub.wires.remove(this);
    if (_heard.isClosed) return;
    unawaited(_heard.close());
    _hub.tell({'type': 'left', 'from': phone});
  }

  @override
  Stream<Object?> get heard => _heard.stream;
  @override
  int? get closeCode => null;
  @override
  void say(String text) => _hub.said(this, (jsonDecode(text) as Map).cast());
  @override
  Future<void> close() async => drop();
}

class _Tokens implements TokenStorage {
  @override
  Future<AuthTokens?> read() async => const AuthTokens(access: 'a', refresh: 'r');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One of the two, with a microphone and a store of its own.
class Phone {
  Phone(this.hub, this.id, this.store, {this.behind = Duration.zero});

  final Hub hub;
  final String id;
  final SoundStore store;

  /// How far its clock is.
  final Duration behind;
  final mic = FakeMicrophone();

  /// In a widget test time goes faster than it does.
  static Duration passed = Duration.zero;

  Dio get _net =>
      Dio(BaseOptions(baseUrl: 'http://x', extra: {'phone': id}))..httpClientAdapter = hub;

  List<dynamic> get overrides => [
    phoneIdProvider.overrideWithValue(id),
    tokenStorageProvider.overrideWithValue(_Tokens()),
    microphoneProvider.overrideWithValue(mic),
    soundClockProvider.overrideWithValue(() => DateTime.now().add(passed).subtract(behind)),
    soundStoreProvider.overrideWith((ref) async => store),
    snailogApiProvider.overrideWithValue(SnailogApiV1(_net)),
    soundFilesProvider.overrideWithValue(_net),
    wireProvider.overrideWithValue((address) => hub.connect(id, address)),
  ];

  late final ProviderContainer app = ProviderContainer(overrides: overrides.cast());
}
