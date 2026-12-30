import 'dart:math' as math;
import 'dart:ui';

import 'things.dart';

/// Cutting a photo on the page into a piece and a photo with a hole. Neither is a new picture:
/// both show the photo as it was taken, and keep only the lines that were cut along.

extension PhotoSpots on Photo {
  /// How wide the whole photo is to its height. It isn't kept, but follows from the part.
  double get _wide => inner.width / inner.height * part.height / part.width;

  /// A height of the photo, in the photo's own measure on the page.
  double get _high => inner.height / part.height;

  /// Where [spot] of the photo, from 0 to 1, is on this thing, whose middle is zero.
  Offset placeOf(Offset spot) {
    final from = spot - part.center;
    return inner.center + _turned(Offset(from.dx * _wide, from.dy), -tilt) * _high;
  }

  /// The other way around.
  Offset spotAt(Offset place) {
    final from = _turned((place - inner.center) / _high, tilt);
    return part.center + Offset(from.dx / _wide, from.dy);
  }
}

Offset _turned(Offset from, double turn) => turn == 0
    ? from
    : Offset(
        from.dx * math.cos(turn) - from.dy * math.sin(turn),
        from.dx * math.sin(turn) + from.dy * math.cos(turn),
      );

/// Two shapes as one. What the engine can't work out stays as [a] is.
Path combined(PathOperation how, Path a, Path b) {
  try {
    return Path.combine(how, a, b);
  } on StateError {
    return a;
  }
}

/// What's within [loops]; one within another is open.
Path pathOf(Iterable<List<Offset>> loops) {
  Path? all;
  for (final loop in loops) {
    // A line that crosses itself has nothing open where it does.
    final one = Path()..addPolygon(loop, true);
    all = all == null ? one : combined(PathOperation.xor, all, one);
  }
  return all ?? Path();
}

List<List<Offset>> _placed(Photo photo, Cut cut) => [
  for (final loop in cut) [for (final spot in loop) photo.placeOf(spot)],
];

final _open = Expando<Path>();
final _shape = Expando<Path>();
final _torn = Expando<Path>();

/// Where [photo] was cut out, its middle being zero; null when it's whole.
Path? openIn(Photo photo) {
  if (photo.holes.isEmpty) return null;
  return _open[photo] ??= photo.holes
      .map(
        (hole) => hole.edge == PieceEdge.torn
            ? _raggedOf(photo, hole.cut)
            : pathOf(_placed(photo, hole.cut)),
      )
      .reduce((all, one) => combined(PathOperation.union, all, one));
}

/// What's there of a piece, its middle being zero; null when [photo] isn't one.
Path? pieceShape(Photo photo) {
  final piece = photo.piece;
  if (piece == null) return null;
  return _shape[photo] ??= _without(pathOf(_placed(photo, piece)), openIn(photo));
}

Path _without(Path shape, Path? open) =>
    open == null ? shape : combined(PathOperation.difference, shape, open);

/// How far the paper goes on past the picture, at most.
double edgeOf(Photo photo) => switch (photo.piece) {
  final piece? => rimOf(photo, piece, photo.edge),
  null => 0,
};

/// The same for something that was cut along [cut]: a hole and what came out of it have the
/// same edge, whatever became of either.
double rimOf(Photo photo, Cut cut, PieceEdge edge) {
  final (short, high) = (_boxOf(photo, cut).size.shortestSide, photo._high);
  return switch (edge) {
    PieceEdge.plain => 0,
    PieceEdge.white => (short * 0.05).clamp(high * 0.006, high * 0.018),
    PieceEdge.torn => (short * 0.11).clamp(high * 0.012, high * 0.036),
  };
}

Rect _boxOf(Photo photo, Cut cut) {
  // Straight on the photo: how a part of it is turned makes no difference.
  var (left, top, right, bottom) = (1.0, 1.0, 0.0, 0.0);
  for (final spot in cut.expand((loop) => loop)) {
    (left, right) = (math.min(left, spot.dx), math.max(right, spot.dx));
    (top, bottom) = (math.min(top, spot.dy), math.max(bottom, spot.dy));
  }
  final high = photo._high;
  return Rect.fromLTRB(
    left * high * photo._wide,
    top * high,
    right * high * photo._wide,
    bottom * high,
  );
}

/// The paper of a torn piece: a white rim, sometimes wide and sometimes hardly there.
Path tornShape(Photo photo) =>
    _torn[photo] ??= _without(_raggedOf(photo, photo.piece!), openIn(photo));

/// Torn along [cut]. It comes out the same for the piece and for the photo it's from: they fit.
Path _raggedOf(Photo photo, Cut cut) {
  final most = rimOf(photo, cut, PieceEdge.torn);
  final chance = math.Random(
    photo.picture.codeUnits.fold<int>(cut.first.length, (sum, one) => sum + one),
  );
  final placed = _placed(photo, cut);
  final loops = <List<Offset>>[];
  for (final loop in placed) {
    // As many teeth however large it is by now.
    final count = loop.length > 60 ? 320 : math.max(12, loop.length * 5);
    final even = _evenly([...loop, loop.first], count);
    var area = 0.0;
    for (final (index, point) in even.indexed) {
      final next = even[(index + 1) % count];
      area += point.dx * next.dy - next.dx * point.dy;
    }
    final side = area < 0 ? 1.0 : -1.0;
    // Wide waves, and the small teeth of paper on them.
    var (wave, to) = (0.6, 0.6);
    final ragged = <Offset>[];
    for (var i = 0; i < count; i++) {
      if (i % 7 == 0) to = 0.15 + chance.nextDouble() * 0.75;
      wave += (to - wave) * 0.3;
      final tooth = (chance.nextDouble() - 0.5) * 0.24;
      final along = even[(i + 1) % count] - even[(i - 1) % count];
      if (along.distance == 0) continue;
      final out = Offset(-along.dy, along.dx) / along.distance * side;
      ragged.add(even[i] + out * most * (wave + tooth).clamp(0.08, 1));
    }
    loops.add(ragged);
  }
  // The rim is folded over itself in a sharp bend: the piece is always all there.
  return combined(PathOperation.union, pathOf(loops), pathOf(placed));
}

/// The white rims there are on [photo] around what was cut out of it, to go along with a pen as
/// wide as `wide`: half of it falls in the hole.
Iterable<({Path along, double wide})> whiteRims(Photo photo) sync* {
  for (final (:cut, :edge) in photo.holes) {
    if (edge != PieceEdge.white) continue;
    yield (along: pathOf(_placed(photo, cut)), wide: rimOf(photo, cut, edge) * 2);
  }
}

/// [count] points at the same distance along the [closed] line, without its last one.
List<Offset> _evenly(List<Offset> closed, int count) {
  final long = lengthOf(closed);
  final points = <Offset>[];
  var (at, done) = (1, 0.0);
  for (var i = 0; i < count; i++) {
    final goal = long * i / count;
    while (at < closed.length - 1 && done + (closed[at] - closed[at - 1]).distance < goal) {
      done += (closed[at] - closed[at - 1]).distance;
      at++;
    }
    final piece = (closed[at] - closed[at - 1]).distance;
    points.add(Offset.lerp(closed[at - 1], closed[at], piece == 0 ? 0 : (goal - done) / piece)!);
  }
  return points;
}

/// The way a finger went around something, without its shaking: where it went on past its own
/// beginning, the rest is left out. Empty when it went nowhere.
List<Offset> tidyLoop(List<Offset> line) {
  if (line.length < 8) return const [];
  var loop = line;
  final (first, last) = (line.length ~/ 4, line.length * 3 ~/ 4);
  search:
  for (var i = 0; i < first; i++) {
    for (var j = line.length - 2; j >= last; j--) {
      if (_crossing(line[i], line[i + 1], line[j], line[j + 1]) case final spot?) {
        loop = [spot, ...line.sublist(i + 1, j + 1)];
        break search;
      }
    }
  }
  final closed = [...loop, loop.first];
  final long = lengthOf(closed);
  if (long == 0) return const [];
  return smoothLine(closed, step: long / 140, rounds: 2)..removeLast();
}

Offset? _crossing(Offset a, Offset b, Offset c, Offset d) {
  final (one, two) = (b - a, d - c);
  final across = one.dx * two.dy - one.dy * two.dx;
  if (across == 0) return null;
  final from = c - a;
  final t = (from.dx * two.dy - from.dy * two.dx) / across;
  final u = (from.dx * one.dy - from.dy * one.dx) / across;
  return t < 0 || t > 1 || u < 0 || u > 1 ? null : a + one * t;
}

/// A line on the photo as it's kept: no more points than it needs, and none of them finer than
/// what's written down, so the hole and the piece have the same one.
Cut keptCut(Photo photo, Iterable<List<Offset>> loops) => [
  for (final loop in loops)
    [
      for (final point in _evenly([...loop, loop.first], math.min(loop.length, 160)))
        switch (photo.spotAt(point)) {
          final spot => Offset(_fine(spot.dx), _fine(spot.dy)),
        },
    ],
];

double _fine(double value) => (value * 10000).roundToDouble() / 10000;

bool sameCut(Cut a, Cut b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final (index, loop) in a.indexed) {
    if (loop.length != b[index].length) return false;
    for (final (at, point) in loop.indexed) {
      if (point != b[index][at]) return false;
    }
  }
  return true;
}

/// Whether along [cut] there's anything of [photo] to cut out.
bool hasSome(Photo photo, Cut cut) {
  final some = _without(pathOf(_placed(photo, cut)), openIn(photo));
  final box = some.getBounds();
  return box.width > 0.5 && box.height > 0.5;
}

/// [photo] cut along [cut]: with a hole, and what came out of it, still in its place.
({Photo left, Photo piece}) cutApart(Photo photo, Cut cut, {required String id}) {
  final box = pathOf(_placed(photo, cut)).getBounds();
  final (middle, inner) = (photo.spotAt(box.center), photo.inner);
  final taken = _open[photo];
  return (
    left: photo.snipped(holes: [...photo.holes, (cut: cut, edge: PieceEdge.plain)]),
    piece: Photo(
      id: id,
      picture: photo.picture,
      look: PhotoLook.plain,
      part: Rect.fromCenter(
        center: middle,
        width: box.width * photo.part.width / inner.width,
        height: box.height * photo.part.height / inner.height,
      ),
      tilt: photo.tilt,
      holes: taken == null
          ? const []
          : [
              for (final hole in photo.holes)
                if (pathOf(_placed(photo, hole.cut)).getBounds().overlaps(box)) hole,
            ],
      piece: cut,
      pose: Pose(photo.pose.outside(box.center), turn: photo.pose.turn, scale: photo.pose.scale),
      size: box.size,
    ),
  );
}

/// The whole photo that [piece] is from, lying so that the piece fits in where it is now, but
/// no larger than [most].
Photo wholeOf(Photo piece, {required String id, required Size most}) {
  final whole = Size(piece.inner.width / piece.part.width, piece.inner.height / piece.part.height);
  const look = PhotoLook.print;
  final size = look.around(whole);
  final fits = math.min(most.width / size.width, most.height / size.height);
  return Photo(
    id: id,
    picture: piece.picture,
    pose: Pose(
      piece.pose.outside(piece.placeOf(const Offset(0.5, 0.5))),
      turn: piece.pose.turn - piece.tilt,
      scale: math.min(piece.pose.scale, fits),
    ),
    size: size,
  );
}
