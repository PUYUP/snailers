import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'sound_piece.dart';

/// What makes a recording be heard. One at a time.
abstract interface class SoundVoice {
  /// What's at [address] (a file, or somewhere on the internet), with [piece] in it, from
  /// [from] milliseconds on. Throws when it can't be heard.
  Future<void> play(SoundPiece piece, Uri address, {required int from, required double speed});

  /// Where it is in the file, in milliseconds.
  int get at;

  /// Everything of the file has been heard.
  bool get isOver;
  Future<void> setSpeed(double speed);
  Future<void> pause();
  Future<void> dispose();
}

final soundVoiceProvider = Provider<SoundVoice Function()>((_) => PhoneVoice.new);

class PhoneVoice implements SoundVoice {
  /// Pens and paper are quiet, and a phone's speaker is small.
  final _louder = AndroidLoudnessEnhancer();
  late final _player = AudioPlayer(audioPipeline: AudioPipeline(androidAudioEffects: [_louder]));
  String? _loaded;

  /// Counts what was asked, so what's late doesn't start after it was stopped.
  int _turn = 0;

  @override
  Future<void> play(
    SoundPiece piece,
    Uri address, {
    required int from,
    required double speed,
  }) async {
    final turn = ++_turn;
    // Parts of the same one are heard from the same file.
    final whole = piece.whole ?? piece;
    if (_loaded != whole.id) {
      _loaded = null;
      await _player.setAudioSource(
        AudioSource.uri(address),
        initialPosition: Duration(milliseconds: from),
      );
      _loaded = whole.id;
      unawaited(_loudness(whole));
    } else {
      await _player.seek(Duration(milliseconds: from));
    }
    if (turn != _turn) return;
    if (_player.speed != speed) await _player.setSpeed(speed);
    if (turn != _turn) return;
    // Only ends when it's all been heard.
    unawaited(_player.play());
  }

  Future<void> _loudness(SoundPiece piece) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _louder.setTargetGain(gainFor(piece));
      await _louder.setEnabled(true);
    } on Object catch (error) {
      debugPrint('Sound: $error');
    }
  }

  /// In decibels: until its loudest moment is nearly as loud as can be.
  static double gainFor(SoundPiece piece) {
    if (piece.levels.isEmpty) return 0;
    final sorted = [...piece.levels]..sort();
    // Something that fell on the table isn't what it's about.
    final loud = sorted[(sorted.length * 0.98).floor().clamp(0, sorted.length - 1)] / 255;
    final decibel = math.pow(loud, 1 / 1.4) * 62 - 62;
    return (-8 - decibel).clamp(0.0, 20.0).toDouble();
  }

  @override
  int get at => _player.position.inMilliseconds;

  @override
  bool get isOver => _player.processingState == ProcessingState.completed;

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> pause() {
    _turn++;
    return _player.pause();
  }

  @override
  Future<void> dispose() {
    _turn++;
    return _player.dispose();
  }
}
