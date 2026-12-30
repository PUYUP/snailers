import 'dart:math' as math;

import '../sound_piece.dart';

/// Something that was done while it was recorded: when, what it's called, and what sort of
/// thing it was.
typedef SoundStep = ({int at, String name, String what});

/// How much is heard of a step. A photo comes after the work that's on it; of a page every
/// touch was recorded, and the sound goes on from there.
({int before, int after}) aroundA(SoundKind kind) =>
    kind == SoundKind.page ? (before: 2000, after: 13000) : (before: 10000, after: 5000);

/// The sound around one step, for others to hear.
class Excerpt {
  const Excerpt(this.step, this.piece, this.from, this.ms);

  /// Without a name when nothing is known of what was done then.
  final SoundStep step;
  final SoundPiece piece;
  final int from;
  final int ms;

  int get began => piece.began + from;
  SoundPiece get sound => piece.part(from, ms);
}

/// Less than this is no sound of anything.
const _least = 2000;

/// What there is to choose of [sound]: around each of its [steps], as far as it was recorded.
/// When none of them was, a few from the whole of it.
List<Excerpt> excerptsOf(SoundOf sound, List<SoundStep> steps) {
  final (:before, :after) = aroundA(sound.about.kind);
  final long = before + after;
  final out = <Excerpt>[];
  for (final step in steps) {
    SoundPiece? best;
    var most = _least - 1;
    for (final piece in sound.pieces) {
      final int heard =
          math.min(piece.ended, step.at + after) - math.max(piece.began, step.at - before);
      if (heard > most) (best, most) = (piece, heard);
    }
    if (best == null) continue;
    final from = math.max(0, math.min(step.at - before - best.began, best.ms - long));
    out.add(Excerpt(step, best, from, math.min(long, best.ms - from)));
  }
  if (out.isNotEmpty) return out;
  final some = math.max(1, math.min(6, sound.ms ~/ long));
  for (var i = 0; i < some; i++) {
    var at = sound.ms * (2 * i + 1) ~/ (2 * some) - long ~/ 2;
    for (final piece in sound.pieces) {
      if (at >= piece.ms) {
        at -= piece.ms;
        continue;
      }
      final from = math.max(0, math.min(at, piece.ms - long));
      final ms = math.min(long, piece.ms - from);
      if (ms >= _least) {
        out.add(Excerpt((at: piece.began + from, name: '', what: ''), piece, from, ms));
      }
      break;
    }
  }
  return out;
}

/// More than this isn't taken for one creation.
const mostExcerpts = 60;
const longestExcerpts = 16 * 60 * 1000;

/// Which of them are chosen to begin with, by their place: about two minutes of every hour, from
/// the beginning to the end.
Set<int> suggested(List<Excerpt> all, int soundMs) {
  final most = math.min(mostExcerpts, 8 * math.max(1, (soundMs / 3600000).ceil()));
  if (all.length <= most) return {for (var i = 0; i < all.length; i++) i};
  return {for (var i = 0; i < most; i++) i * (all.length - 1) ~/ (most - 1)};
}

/// What [chosen] is when nothing is heard twice: those that run into each other are one.
List<SoundPiece> partsOf(Iterable<Excerpt> chosen) {
  final sorted = [...chosen]..sort((a, b) => a.began.compareTo(b.began));
  final out = <(SoundPiece, int, int)>[];
  for (final one in sorted) {
    final (from, to) = (one.from, one.from + one.ms);
    final same = out.lastIndexWhere((other) => other.$1.id == one.piece.id);
    if (same >= 0 && out[same].$3 >= from) {
      out[same] = (one.piece, out[same].$2, math.max(out[same].$3, to));
    } else {
      out.add((one.piece, from, to));
    }
  }
  return [for (final (piece, from, to) in out) piece.part(from, to - from)];
}

int lengthOf(Iterable<SoundPiece> parts) => parts.fold(0, (sum, part) => sum + part.ms);
