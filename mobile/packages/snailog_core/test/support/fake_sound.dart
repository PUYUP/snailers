import 'dart:async';
import 'dart:typed_data';

import 'package:snailog_core/src/features/sound/microphone.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_voice.dart';

/// What's in frame [index]; how long it is differs, as with real sound.
List<int> payload(int index) => List.filled(20 + index % 7, index % 251);

/// [count] frames of 32 ms as a microphone gives them: 32 kHz, one channel.
Uint8List adts(int count) {
  final out = BytesBuilder();
  for (var i = 0; i < count; i++) {
    final inside = payload(i);
    final length = inside.length + 7;
    out
      ..add([
        0xff,
        0xf9,
        1 << 6 | 5 << 2,
        1 << 6 | length >> 11,
        length >> 3 & 0xff,
        (length & 7) << 5 | 0x1f,
        0xfc,
      ])
      ..add(inside);
  }
  return out.toBytes();
}

class FakeMicrophone implements Microphone {
  bool allowed = true;
  bool awake = false;

  /// What the phone says about it meanwhile.
  String says = '';
  double loud = 0.5;
  StreamController<Uint8List>? _open;

  bool get isOpen => _open != null;
  void hear(Uint8List bytes) => _open?.add(bytes);

  @override
  bool isThere = true;

  @override
  Future<bool> isAllowed() async => allowed;

  @override
  Future<Stream<Uint8List>> open() async => (_open = StreamController()).stream;

  @override
  Future<double> level() async => loud;

  @override
  Future<void> close() async {
    final open = _open;
    _open = null;
    unawaited(open?.close());
  }

  @override
  Future<void> stayAwake({required bool on, String title = '', String text = ''}) async {
    awake = on;
    says = title;
  }

  @override
  Future<int?> battery() async => 82;
}

class FakeVoice implements SoundVoice {
  ({String id, int from, double speed})? playing;
  double speed = 1;

  @override
  int at = 0;

  @override
  bool isOver = false;

  @override
  Future<void> play(
    SoundPiece piece,
    Uri address, {
    required int from,
    required double speed,
  }) async {
    playing = (id: piece.id, from: from, speed: speed);
    at = from;
    isOver = false;
  }

  @override
  Future<void> setSpeed(double speed) async => this.speed = speed;

  @override
  Future<void> pause() async => playing = null;

  @override
  Future<void> dispose() async => playing = null;
}
