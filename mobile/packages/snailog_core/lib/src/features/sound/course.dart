import 'dart:math' as math;

import 'sound_piece.dart';

/// One stretch of a [Course]: from [at] on, for [ms], it's the time that [began] at. With a
/// [piece] it can be heard, from [from] in it.
typedef _Stretch = ({int at, int ms, int began, int real, SoundPiece? piece, int from});

/// Someone at their journal, to go through again in the time it took. The sound leads, second
/// for second; the picture beside it is always the one of that moment. Where nothing was
/// recorded, there's no waiting for a next thing to happen.
class Course {
  Course._(this._stretches, this.steps)
    : ms = _stretches.isEmpty ? 0 : _stretches.last.at + _stretches.last.ms;

  /// [moments]: when something is to be seen, in milliseconds since 1970; [steps] those worth a
  /// stop. Both the oldest first.
  factory Course({
    required Iterable<SoundPiece> pieces,
    Iterable<int> moments = const [],
    List<int> steps = const [],
  }) {
    final sounds = [...pieces]..sort((a, b) => a.began.compareTo(b.began));
    final silent = [...moments, ...steps]..sort();
    final out = <_Stretch>[];
    var at = 0;
    void add(int began, int real, int ms, [SoundPiece? piece, int from = 0]) {
      if (ms <= 0) return;
      // Things that follow each other in the time they took are one stretch.
      if (out.lastOrNull case final last?
          when piece == null &&
              last.piece == null &&
              ms == real &&
              last.ms == last.real &&
              last.began + last.real == began) {
        out.last = (
          at: last.at,
          ms: last.ms + ms,
          began: last.began,
          real: last.real + real,
          piece: null,
          from: 0,
        );
      } else {
        out.add((at: at, ms: ms, began: began, real: real, piece: piece, from: from));
      }
      at += ms;
    }

    var next = 0;
    // What happened between [from] and [to] without a sound; null is as far as there is.
    void quiet(int? from, int? to) {
      var before = from;
      while (next < silent.length && (to == null || silent[next] < to)) {
        final now = silent[next++];
        if (before != null && now > before) add(before, now - before, math.min(now - before, wait));
        before = math.max(before ?? now, now);
      }
      if (to != null && before != null && to > before) {
        add(before, to - before, math.min(to - before, wait));
      }
    }

    int? until;
    for (final sound in sounds) {
      // Two phones can have heard the same: once is enough.
      final from = math.max(0, (until ?? sound.began) - sound.began);
      if (from >= sound.ms) continue;
      quiet(until, sound.began + from);
      add(sound.began + from, sound.ms - from, sound.ms - from, sound, from);
      until = sound.ended;
      while (next < silent.length && silent[next] <= until) {
        next++;
      }
    }
    quiet(until, null);
    return Course._(out, [
      for (final step in {...steps}) step,
    ]);
  }

  /// Only the sounds, one behind the other: what others hear when that's all they may.
  factory Course.excerpts(Iterable<SoundPiece> pieces, {List<int> steps = const []}) {
    var at = 0;
    final out = <_Stretch>[];
    for (final piece in [...pieces]..sort((a, b) => a.began.compareTo(b.began))) {
      out.add((at: at, ms: piece.ms, began: piece.began, real: piece.ms, piece: piece, from: 0));
      at += piece.ms;
    }
    return Course._(out, steps);
  }

  /// The longest nothing happens while there's no sound.
  static const wait = 700;

  final List<_Stretch> _stretches;

  /// How long it is.
  final int ms;

  /// When its steps were, in milliseconds since 1970.
  final List<int> steps;

  bool get isEmpty => ms == 0;
  bool get isHeard => _stretches.any((one) => one.piece != null);

  _Stretch _in(int position) {
    var (low, high) = (0, _stretches.length - 1);
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      _stretches[middle].at <= position ? low = middle : high = middle - 1;
    }
    return _stretches[low];
  }

  /// The time it was at [position], in milliseconds since 1970.
  int timeAt(int position) {
    if (isEmpty) return 0;
    final it = _in(position.clamp(0, ms));
    final part = math.min(position - it.at, it.ms);
    return it.began + (it.ms == it.real ? part : (part * it.real / it.ms).round());
  }

  /// Where in it that was; the nearest there is.
  int positionOf(int time) {
    if (isEmpty) return 0;
    var (low, high) = (0, _stretches.length - 1);
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      _stretches[middle].began <= time ? low = middle : high = middle - 1;
    }
    final it = _stretches[low];
    final part = (time - it.began).clamp(0, it.real);
    return it.at + (it.ms == it.real ? part : (part * it.ms / it.real).round());
  }

  /// What's to be heard at [position]; null when that's nothing.
  ({SoundPiece piece, int from, int begins, int ends})? soundAt(int position) {
    if (isEmpty || position >= ms) return null;
    final it = _in(math.max(0, position));
    final piece = it.piece;
    if (piece == null) return null;
    return (
      piece: piece,
      from: it.from + math.max(0, position - it.at),
      begins: it.at - it.from,
      ends: it.at + it.ms,
    );
  }

  /// Where the next sound begins from [position] on.
  int? nextSound(int position) {
    for (final it in _stretches) {
      if (it.piece != null && it.at + it.ms > position) return math.max(it.at, position);
    }
    return null;
  }

  /// Which step it's at: the last one that came; -1 before the first.
  int stepAt(int position) {
    final time = timeAt(position);
    var count = 0;
    while (count < steps.length && steps[count] <= time) {
      count++;
    }
    return count - 1;
  }

  /// Its wave in [bars] bars, 0 to 1 each; flat where there's no sound.
  List<double> wave(int bars) {
    final out = List.filled(bars, 0.0);
    if (isEmpty) return out;
    var most = 0;
    for (final (:at, ms: long, began: _, real: _, :piece, :from) in _stretches) {
      if (piece == null || piece.levels.isEmpty) continue;
      for (var bar = at * bars ~/ ms; bar < bars && bar * ms < (at + long) * bars; bar++) {
        int level(double position) =>
            ((from + position - at) * SoundPiece.levelsASecond / 1000).floor();
        final first = level(bar * ms / bars).clamp(0, piece.levels.length - 1);
        final last = level((bar + 1) * ms / bars).clamp(first, piece.levels.length - 1);
        for (var i = first; i <= last; i++) {
          out[bar] = math.max(out[bar], piece.levels[i] / 255);
          most = math.max(most, piece.levels[i]);
        }
      }
    }
    final louder = most == 0 ? 1.0 : math.min(3.0, 255 / most);
    return [for (final one in out) math.min(1, one * louder)];
  }
}
