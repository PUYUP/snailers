import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'course.dart';
import 'sound_piece.dart';
import 'sound_voice.dart';

/// How the sound is right now, to say so.
enum Heard {
  /// As it was.
  asItWas,

  /// Slower or faster, along with the picture.
  slower,
  faster,

  /// Too fast or too slow to be heard.
  tooFast,
  tooSlow,

  /// Nothing was recorded then.
  nothing,

  /// It was, but it can't be had now.
  missing,

  /// A video without a sound.
  silent,

  /// A video that can't be played.
  unseen,
}

/// Goes through a [Course]. As long as there's sound that's the clock: a picture can wait a
/// moment, but a sound that waits is broken. Without it time runs by itself.
class Replay extends ChangeNotifier {
  Replay(this.course, {required this._voice, required this._address, required TickerProvider on}) {
    _ticker = on.createTicker(_tick);
  }

  final Course course;
  final SoundVoice _voice;

  /// Where to hear a piece; null when it's nowhere to be had.
  final Future<Uri?> Function(SoundPiece piece) _address;

  static const speeds = [0.25, 0.5, 1.0, 2.0, 4.0, 8.0];
  static bool _sounds(double speed) => speed >= 0.5 && speed <= 2;

  late final Ticker _ticker;
  Duration _last = Duration.zero;

  /// Where it is, in milliseconds: rings on every frame.
  late final ValueNotifier<double> position = ValueNotifier(0);
  int get at => position.value.round();

  /// The time it was then, between two milliseconds too: for what moves.
  double get preciseTime {
    final whole = position.value.floor();
    return course.timeAt(whole) + (position.value - whole);
  }

  DateTime get time => DateTime.fromMillisecondsSinceEpoch(course.timeAt(at));

  bool _playing = false;
  bool get playing => _playing;
  double _speed = 1;
  double get speed => _speed;
  bool get isOver => at >= course.ms;

  /// A finger is on it.
  bool get held => _held;
  bool _held = false;

  /// What's being heard, and what couldn't be.
  SoundPiece? _heard;
  bool _coming = false;
  final _missing = <String>{};
  int _turn = 0;
  bool _gone = false;

  Heard get heard {
    final sound = course.soundAt(math.min(at, math.max(0, course.ms - 1)));
    if (sound == null) return Heard.nothing;
    final whole = sound.piece.whole ?? sound.piece;
    if (_missing.contains(sound.piece.id)) return whole.isFilm ? Heard.unseen : Heard.missing;
    if (whole.isSilent) return Heard.silent;
    if (_speed > 2) return Heard.tooFast;
    if (_speed < 0.5) return Heard.tooSlow;
    if (_speed < 1) return Heard.slower;
    if (_speed > 1) return Heard.faster;
    return Heard.asItWas;
  }

  Heard? _said;

  void play() {
    if (_playing || course.isEmpty) return;
    if (isOver) position.value = 0;
    _playing = true;
    _last = Duration.zero;
    unawaited(_ticker.start().catchError((Object _) {}));
    _sound();
    notifyListeners();
  }

  void pause() {
    if (!_playing) return;
    _playing = false;
    _ticker.stop();
    _hush();
    notifyListeners();
  }

  /// At another speed, with the sound along with it.
  void go(double speed) {
    if (speed == _speed) return;
    final was = _sounds(_speed);
    _speed = speed;
    if (was && _sounds(speed) && _heard != null) {
      unawaited(_voice.setSpeed(speed).catchError(_wrong));
    } else {
      _hush();
      _sound();
    }
    notifyListeners();
  }

  /// To another moment. While a finger [holds] it there's nothing to be heard.
  void seek(num to, {bool holds = false}) {
    position.value = to.clamp(0, course.ms).toDouble();
    if (holds && !_held) _hush();
    final let = _held && !holds;
    _held = holds;
    if (!holds) {
      if (!let) _hush();
      _sound();
    }
    notifyListeners();
  }

  /// To the step before, or after. One that was only just begun goes back to the one before.
  void step(int by) {
    final now = course.stepAt(at + 1);
    var next = now + by;
    if (by < 0 && now >= 0 && at - course.positionOf(course.steps[now]) > 3000) next = now;
    seek(
      next < 0
          ? 0
          : next >= course.steps.length
          ? course.ms
          : course.positionOf(course.steps[next]),
    );
  }

  void _tick(Duration elapsed) {
    final went = (elapsed - _last).inMicroseconds / 1000;
    _last = elapsed;
    if (_held) return;
    final sound = course.soundAt(at);
    if (_heard case final heard? when sound?.piece.id == heard.id) {
      if (_coming) return; // it waits for its sound
      final now = sound!.begins + _voice.at - heard.offset;
      // Never back: what's told of it comes in jumps.
      if (now > position.value) position.value = math.min(now.toDouble(), sound.ends.toDouble());
      if (_voice.isOver) position.value = sound.ends.toDouble();
    } else {
      position.value = math.min(position.value + went * _speed, course.ms.toDouble());
    }
    if (isOver) return pause();
    if (course.soundAt(at)?.piece.id != _heard?.id || (_heard == null && sound != null)) _sound();
    if (heard != _said) {
      _said = heard;
      notifyListeners();
    }
  }

  /// Lets hear what's at this moment, if that's possible now.
  void _sound() {
    if (!_playing || _held || _gone) return;
    final sound = course.soundAt(at);
    if (sound == null || !_sounds(_speed) || _missing.contains(sound.piece.id)) return _hush();
    if (_heard?.id == sound.piece.id) return;
    _heard = sound.piece;
    _coming = true;
    unawaited(_begin(sound.piece, sound.from, ++_turn));
  }

  Future<void> _begin(SoundPiece piece, int from, int turn) async {
    try {
      final address = await _address(piece);
      if (turn != _turn) return;
      if (address == null) throw StateError('nowhere to be had');
      await _voice
          .play(piece, address, from: from + piece.offset, speed: _speed)
          .timeout(_patience);
      if (turn == _turn) _coming = false;
    } on Object catch (error) {
      if (turn != _turn) return;
      debugPrint('Sound: $error');
      _missing.add(piece.id);
      _hush();
      if (!_gone) notifyListeners();
    }
  }

  static const _patience = Duration(seconds: 12);

  void _hush() {
    _turn++;
    if (_heard == null) return;
    _heard = null;
    _coming = false;
    unawaited(_voice.pause().catchError(_wrong));
  }

  static void _wrong(Object error) => debugPrint('Sound: $error');

  @override
  void dispose() {
    _gone = true;
    _turn++;
    _ticker.dispose();
    unawaited(_voice.dispose().catchError(_wrong));
    position.dispose();
    super.dispose();
  }
}
