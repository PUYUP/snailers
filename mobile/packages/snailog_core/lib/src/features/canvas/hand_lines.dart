/// Lines of handwriting on paper that has none: which stroke is on which, and how each is to be to
/// stand on a line of the planner. Nobody writes quite straight, or as large as the line before.
library;

import 'dart:math' as math;
import 'dart:ui';

import 'hand.dart';
import 'things.dart';

/// Where the middle of the ink of a stroke is, and how long it is.
typedef _Weight = ({Offset middle, double long});
final _weights = Expando<_Weight>();

_Weight _weightOf(Stroke one) => _weights[one] ??= () {
  final points = one.points;
  var (sum, long) = (Offset.zero, 0.0);
  for (var i = 1; i < points.length; i++) {
    final part = (points[i] - points[i - 1]).distance;
    sum += (points[i] + points[i - 1]) / 2 * part;
    long += part;
  }
  return long < 0.01 ? (middle: one.box.center, long: 0.1) : (middle: sum / long, long: long);
}();

/// Strokes that were made one after the other in the same place: a letter, a sign, or a word when
/// the pen wasn't lifted.
class _Letter {
  _Letter(int index, Stroke one) : strokes = [index], box = one.box, _sum = Offset.zero, long = 0 {
    _weigh(one);
  }

  final List<int> strokes;
  Rect box;
  Offset _sum;
  double long;

  Offset get middle => _sum / long;

  void _weigh(Stroke one) {
    final (middle: at, long: its) = _weightOf(one);
    _sum += at * its;
    long += its;
  }

  void add(int index, Stroke one) {
    strokes.add(index);
    box = box.expandToInclude(one.box);
    _weigh(one);
  }

  /// Whether [one] is above, below or across this one, and close to it.
  bool holds(Stroke one) {
    final its = one.box;
    final (wide, slim) = box.width < its.width ? (its, box) : (box, its);
    if (slim.center.dx < wide.left || slim.center.dx > wide.right) return false;
    final apart = math.max(box.top, its.top) - math.min(box.bottom, its.bottom);
    return apart < math.max(box.height, its.height) * 0.35;
  }
}

/// A line of words. [known] when it was on a line of the planner before, and it's that one.
class InkLine {
  InkLine(this.known);

  final int? known;

  /// The strokes on it, in the order they were made.
  final List<int> strokes = [];
  final List<_Letter> _letters = [];
  Rect? _box;
  Rect get box => _box ?? Rect.zero;

  /// How many times as large it is in the planner, and where on the sheet it stands: at [base] on
  /// its left, and [slope] further down for each millimetre to the right.
  double scale = 1, base = 0, slope = 0;

  /// How high its small letters are, when that's clear.
  double? letters;

  void _add(_Letter one) {
    strokes.addAll(one.strokes);
    _letters.add(one);
    _box = _box?.expandToInclude(one.box) ?? one.box;
  }

  List<_Letter> _near(double x) {
    final near = [for (final one in _letters) (_besides(one.box, x), one)]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, one) in near.take(5)) one];
  }

  /// Where its middle is around [x]: that of the nearest letters.
  double _levelAt(double x) => _median([for (final one in _near(x)) one.middle.dy]);

  /// How much of [one] is as high as those around it are.
  double _beside(_Letter one) {
    final near = _near(one.middle.dx);
    final top = near.map((its) => its.box.top).reduce(math.min);
    final bottom = near.map((its) => its.box.bottom).reduce(math.max);
    return (math.min(bottom, one.box.bottom) - math.max(top, one.box.top)) /
        math.max(0.1, one.box.height);
  }

  static double _besides(Rect box, double x) => math.max(0, math.max(box.left - x, x - box.right));

  /// How high one line is on the sheet, as large as this one is written; where this one begins
  /// there, and where the next one can.
  double get high => Hand.high / scale;
  double get top => base + math.min(0, slope * box.width) - _foot / scale;
  double get end => base + math.max(0, slope * box.width) + (Hand.high - _foot) / scale;
}

double _median(List<double> all) {
  all.sort();
  final half = all.length ~/ 2;
  return all.length.isOdd ? all[half] : (all[half - 1] + all[half]) / 2;
}

/// The middle one of [all], or the one at [part], where each counts as much as it weighs.
double _weighed(List<(double value, double weight)> all, [double part = 0.5]) {
  all.sort((a, b) => a.$1.compareTo(b.$1));
  final half = all.fold(0.0, (sum, one) => sum + one.$2) * part;
  var sum = 0.0;
  for (final (value, weight) in all) {
    if ((sum += weight) >= half) return value;
  }
  return all.last.$1;
}

/// The lines of [strokes] from the top down. [known] has those that were on a line already. With
/// [square] letters are as high as they're wide and fill their line, as in Chinese, Japanese and
/// Korean. [usual] is how high the small letters of who wrote it are.
List<InkLine> linesIn(
  List<Stroke> strokes, {
  Map<Stroke, int> known = const {},
  bool square = false,
  double usual = usualHigh,
}) {
  if (strokes.isEmpty) return const [];
  final lines = <InkLine>[];
  final there = <int, InkLine>{};
  final letters = <_Letter>[];
  final old = <_Letter>{};
  _Letter? last;
  int? on;
  for (final (index, one) in strokes.indexed) {
    final its = known[one];
    if (last != null && on == its && last.holds(one)) {
      last.add(index, one);
      continue;
    }
    last = _Letter(index, one);
    on = its;
    letters.add(last);
    if (its == null) continue;
    old.add(last);
  }
  final size = _sizeOf(letters);
  for (final one in old) {
    final its = known[strokes[one.strokes.first]]!;
    final line = there[its] ??= () {
      final line = InkLine(its);
      lines.add(line);
      return line;
    }();
    line._add(one);
  }

  // First what's large enough to say where a line is.
  final small = <_Letter>[];
  InkLine? now;
  for (final one in letters) {
    if (old.contains(one)) continue;
    if (one.box.height < size * 0.28) {
      small.add(one);
      continue;
    }
    InkLine? best;
    var least = double.infinity;
    for (final line in lines) {
      var away = (one.middle.dy - line._levelAt(one.middle.dx)).abs() / size;
      // Right below what's there, or above it, is another line; but not one letter of a word that
      // was forgotten.
      final stacked = _isStacked(one, line, size);
      // Nobody begins another line where this one ends.
      final goesOn =
          identical(line, now) &&
          one.box.left > line.box.left + size * 0.8 &&
          one.box.right > line.box.right - size * 0.3;
      final most = goesOn
          ? 1.15
          : stacked
          ? 0.45
          : 0.72;
      if (away > most && (stacked && !goesOn || line._beside(one) < 0.6)) continue;
      if (identical(line, now)) away *= 0.8;
      if (away < least) (best, least) = (line, away);
    }
    if (best == null) lines.add(best = InkLine(null));
    best._add(one);
    now = best;
  }

  // Then dots, commas and bars: with the letter they're at, and were made after.
  final sure = [
    for (final line in lines)
      for (final one in line._letters) (one, line),
  ];
  for (final one in small) {
    InkLine? best;
    var least = double.infinity;
    for (final (letter, line) in sure) {
      final (a, b) = (one.box, letter.box);
      final beside = math.max(0.0, math.max(a.left - b.right, b.left - a.right));
      final above = math.max(0.0, math.max(a.top - b.bottom, b.top - a.bottom));
      final later = math.min(8, (one.strokes.first - letter.strokes.last).abs() - 1);
      final away = Offset(beside, above * 1.3).distance / size + later * 0.09;
      if (away < least) (best, least) = (line, away);
    }
    if (least > 1.6) {
      best = null;
      for (final line in lines) {
        final away = (one.middle.dy - line._levelAt(one.middle.dx)).abs() / size;
        if (away < 1 && away < least) (best, least) = (line, away);
      }
      if (best == null) lines.add(best = InkLine(null));
    }
    best!._add(one);
  }
  for (final line in lines) {
    line.strokes.sort();
  }
  lines.sort((a, b) => a.box.center.dy.compareTo(b.box.center.dy));
  _setOut(lines, strokes, size, square: square, usual: usual);
  return lines;
}

/// How high letters are, those that go up or down from the others.
double _sizeOf(List<_Letter> letters) =>
    math.max(1.2, _weighed([for (final one in letters) (one.box.height, one.long)], 0.75));

bool _isStacked(_Letter one, InkLine line, double size) => line._letters.any((other) {
  final (a, b) = (one.box, other.box);
  final over = math.min(a.right, b.right) - math.max(a.left, b.left);
  final apart = math.max(a.top, b.top) - math.min(a.bottom, b.bottom);
  return over > math.min(a.width, b.width) * 0.5 && apart > -size * 0.15;
});

/// How high small letters are on a sheet, as long as it isn't known how large somebody writes.
const usualHigh = 3.6;

/// How high small letters are on a line of the planner, and how high square ones; and where they
/// stand on it, which leaves room for the tails of those that have one.
const _letterHigh = 3.1, _squareHigh = 8.4, _foot = 9.6;

/// How each of [lines] is to be that isn't known.
void _setOut(
  List<InkLine> lines,
  List<Stroke> strokes,
  double size, {
  required bool square,
  required double usual,
}) {
  final fresh = <(InkLine, _Measure)>[];
  for (final line in lines) {
    if (line.known case final known?) {
      line.base = known * Hand.high + _foot;
    } else {
      // Somebody may write twice as large as what's there.
      final its = line._letters.length < 4 ? size : _sizeOf(line._letters);
      fresh.add((line, _measured(line, strokes, its, square: square, usual: usual)));
    }
  }
  if (fresh.isEmpty) return;
  // All of them together, for those that have only a letter or two.
  final sum = fresh.fold(2.0, (sum, one) => sum + one.$2.marks);
  final all = math.exp(
    fresh.fold(2 * math.log(usual), (sum, one) => sum + one.$2.marks * math.log(one.$2.high)) / sum,
  );
  for (final (line, its) in fresh) {
    final own = math.min(1, its.marks / 10);
    final high = math.exp(own * math.log(its.high) + (1 - own) * math.log(all));
    line
      ..letters = its.isSure && its.marks >= 6 ? its.high : null
      ..slope = its.slope
      ..base = its.base
      // All of it is on its line, but for the end of a tail.
      ..scale = [
        _letterHigh / high,
        10 / math.max(0.1, its.up),
        4.6 / math.max(0.1, its.down),
      ].reduce(math.min).clamp(0.15, 3);
  }
}

/// [high] are its small letters, as large as [_letterHigh]; [up] and [down] how far it goes from
/// where it stands. [marks]: how much that was measured by; and there's no doubt about it when it
/// [isSure].
typedef _Measure = ({
  double slope,
  double base,
  double high,
  double up,
  double down,
  int marks,
  bool isSure,
});

_Measure _measured(
  InkLine line,
  List<Stroke> strokes,
  double size, {
  required bool square,
  required double usual,
}) {
  final left = line.box.left;
  final letters = [
    for (final one in line._letters)
      if (one.box.height >= size * 0.28) one,
  ];
  final most = letters.isEmpty ? line._letters : letters;
  // Where letters begin and end. Most of them stand on the line and are as high as small ones. In
  // a word that was written in one go it's where the pen turns that says so.
  final (above, below) = (<Offset>[], <Offset>[]);
  for (final one in most) {
    if (square || one.box.width <= one.box.height * 2.2) {
      // Without its dot, and the bar that goes through it.
      final body = [
        for (final index in one.strokes)
          if (strokes[index].box case final box when square || box.height > size * 0.28) box,
      ];
      if (body.isNotEmpty) {
        final x = one.box.center.dx - left;
        above.add(Offset(x, body.map((box) => box.top).reduce(math.min)));
        below.add(Offset(x, body.map((box) => box.bottom).reduce(math.max)));
        continue;
      }
    }
    for (final index in one.strokes) {
      _turns(
        [for (final at in strokes[index].points) Offset(at.dx - left, at.dy)],
        size * 0.13,
        above,
        below,
      );
    }
  }
  final slope = _slopeOf(above, below, size);
  double level(Offset at) => at.dy - slope * at.dx;
  double topOf(_Letter one) => level(Offset(one.box.center.dx - left, one.box.top));
  double bottomOf(_Letter one) => level(Offset(one.box.center.dx - left, one.box.bottom));
  final (up, down) = (most.map(topOf).reduce(math.min), most.map(bottomOf).reduce(math.max));
  if (square) {
    final bottom = _median([for (final one in most) bottomOf(one)]);
    final high = _weighed([for (final one in most) (one.box.height, one.long)]);
    // It stands a little below the line there.
    final base = bottom - high * 0.08;
    return (
      slope: slope,
      base: base,
      high: math.max(high, 0.6) * _letterHigh / _squareHigh,
      up: base - up,
      down: down - base,
      marks: most.length * 2,
      isSure: false,
    );
  }
  final tops = [for (final at in above) level(at)];
  final bottoms = [for (final at in below) level(at)];
  if (tops.isEmpty || bottoms.isEmpty) {
    return (slope: slope, base: down, high: usual, up: down - up, down: 0, marks: 0, isSure: false);
  }
  final base = _mostAt(bottoms, size * 0.16);
  final top = -_mostAt([for (final one in tops) -one], size * 0.16);
  final core = math.max(size * 0.2, base - top);
  // With nothing above or below them they're small letters, or else capitals or figures: that's
  // told by how large somebody writes.
  final apart = ((down - up) / core - 1).clamp(0.0, 1.0);
  final isSmall = (1 - (core / usual - 1) / 0.7).clamp(0.0, 1.0);
  return (
    slope: slope,
    base: base,
    high: core / (1.8 - 0.8 * math.max(isSmall, apart)),
    up: base - up,
    down: down - base,
    marks: tops.length,
    isSure: apart > 0.6,
  );
}

/// Where most of [all] are, within [near] of each other; the least of those when there are as many
/// somewhere else. Tails go far down and stems far up, but not all as far.
double _mostAt(List<double> all, double near) {
  all.sort();
  var (from, count) = (0, 0);
  for (var start = 0, end = 0; start < all.length; start++) {
    while (end < all.length && all[end] <= all[start] + near * 2) {
      end++;
    }
    if (end - start > count) (from, count) = (start, end - start);
  }
  return _median(all.sublist(from, from + count));
}

/// How far it goes down for each millimetre to the right: with that, most of [below] stand on a
/// line, and most of [above] are as high.
double _slopeOf(List<Offset> above, List<Offset> below, double size) {
  if (below.length < 3) return 0;
  final near = size * 0.16;
  // Not each with each, when there are many.
  List<Offset> some(List<Offset> all) {
    final step = (all.length / 24).ceil();
    return step < 2 ? all : [for (var i = 0; i < all.length; i += step) all[i]];
  }

  double together(List<Offset> all, double slope) {
    final at = [for (final one in all) one.dy - slope * one.dx];
    var most = 0.0;
    for (final middle in at) {
      var sum = 0.0;
      for (final one in at) {
        final away = (one - middle).abs() / near;
        if (away < 1) sum += 1 - away * away;
      }
      if (sum > most) most = sum;
    }
    return most;
  }

  final (tops, bottoms) = (some(above), some(below));
  var (best, most) = (0.0, double.negativeInfinity);
  void weigh(double slope) {
    // It has to be clear that it isn't straight.
    final sum = together(bottoms, slope) + together(tops, slope) * 0.6 - slope.abs() * 7;
    if (sum > most + 0.001) (best, most) = (slope, sum);
  }

  weigh(0);
  for (var step = 1; step <= 12; step++) {
    weigh(step * 0.02);
    weigh(step * -0.02);
  }
  final about = best;
  weigh(about + 0.01);
  weigh(about - 0.01);
  return best;
}

/// Where a stroke turns to go down, and to go up again; also its ends. Less than [least] is only
/// a hand that isn't steady.
void _turns(List<Offset> points, double least, List<Offset> tops, List<Offset> bottoms) {
  final first = points.first;
  var (way, far) = (0, first);
  for (final at in points.skip(1)) {
    if (way == 0) {
      if ((at.dy - first.dy).abs() < least) continue;
      way = at.dy > first.dy ? 1 : -1;
      (way > 0 ? tops : bottoms).add(first);
      far = at;
    } else if ((at.dy - far.dy) * way > 0) {
      far = at;
    } else if ((far.dy - at.dy).abs() > least) {
      (way > 0 ? bottoms : tops).add(far);
      (way, far) = (-way, at);
    }
  }
  if (way != 0) (way > 0 ? bottoms : tops).add(far);
}

/// [stroke] of [line] as it is in the planner, where that begins at [from].
Stroke straightened(Stroke stroke, InkLine line, double from) {
  final InkLine(:scale, :base, :slope, box: Rect(:left)) = line;
  return Stroke(
    nib: stroke.nib,
    color: stroke.color,
    // A pen is as thick as it is; what's marked is as high as its words.
    size: stroke.nib == Nib.marker ? stroke.size * scale : stroke.size,
    points: [
      for (final at in stroke.points)
        Offset(
          from + (at.dx - left) * scale,
          _foot + (at.dy - slope * (at.dx - left) - base) * scale,
        ),
    ],
    pressures: stroke.pressures,
  );
}
