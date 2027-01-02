/// What someone wrote by hand in a planner, as it was written: lines of ink on a line of paper.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:crypto/crypto.dart' show sha1;

import 'things.dart';

/// Handwriting, in one row or more. It's measured on a line that's [high]: where that's lower on
/// a page, all of it is smaller, the ink as well.
class Hand {
  Hand(List<List<Stroke>> this._rows) : _mark = null;
  Hand._called(String this._mark) : _rows = null;

  /// From [json] with all of its lines, or from a [mark] of what this phone has. Null when
  /// there's no ink in it, or nothing this app can read.
  static Hand? read(Object? json) {
    if (json is String) return Hands.called(json);
    if (json is! Map<String, Object?>) return null;
    try {
      final rows = [
        for (final row in json['rows']! as List<Object?>)
          [for (final one in row! as List<Object?>) ?_stroke(one! as Map<String, Object?>)],
      ];
      while (rows.isNotEmpty && rows.last.isEmpty) {
        rows.removeLast();
      }
      return rows.isEmpty ? null : Hand(rows);
    } on Object {
      return null;
    }
  }

  /// A line on the page of a day, in millimetres.
  static const high = 13.5;

  /// How high a line is for letters of 1, and where on it they stand.
  static const tall = 32 / 18, foot = 10.2;

  /// What has no colour of its own: it's written in that of the words.
  static const ink = Color(0x00000000);

  /// As many as anybody writes; the server takes no more.
  static const mostRows = 40, mostStrokes = 1500;

  final List<List<Stroke>>? _rows;
  final String? _mark;

  /// Nothing in it when its file is lost.
  late final List<List<Stroke>> rows = _rows ?? Hands._read(_mark!) ?? const [];

  /// What it's called: the same for the same ink, on every phone.
  late final String mark = Hands._add(this);
  late final String _sum =
      _mark ?? sha1.convert(utf8.encode(jsonEncode(json))).toString().substring(0, 20);

  bool get isEmpty => rows.every((row) => row.isEmpty);

  Iterable<Stroke> get strokes => rows.expand((row) => row);

  static double widthOf(Iterable<Stroke> row) =>
      row.fold(0, (most, one) => math.max(most, one.box.right));

  /// How far to the right each row goes.
  late final List<double> widths = [for (final row in rows) widthOf(row)];
  double get width => widths.fold(0, math.max);

  /// [strokes] in [row], and what's in the others.
  Hand withRow(int row, List<Stroke> strokes) => Hand([
    for (var at = 0; at < math.max(rows.length, row + 1); at++)
      if (at == row) strokes else at < rows.length ? rows[at] : const [],
  ]);

  /// How high each row is when there's more than one on a line, by how many.
  static const _closer = [1.0, 0.62, 0.44];

  /// One line of it on a line with [room] for so much: what's far too long for that is over two
  /// rows or three, or it would be too small to read. Also how large it is there.
  ({Hand hand, double scale}) folded(double room) {
    final wide = width;
    if (rows.length != 1 || wide <= room * 1.35) return (hand: this, scale: 1);
    final words = _words;
    (HandWrap?, double) best = (null, _closer[0] * math.min(1, room / wide));
    for (var count = 2; count <= _closer.length; count++) {
      for (var most = wide / count; most < wide; most += wide * 0.03) {
        final all = words.within(most);
        if (all.rows > count) continue;
        final scale = math.min(_closer[count - 1], room / all.needs);
        if (scale > best.$2 * 1.08) best = (all, scale);
        break;
      }
    }
    final (all, scale) = best;
    return all == null || all.rows == 1
        ? (hand: this, scale: 1)
        : (hand: Hand(words.over(all)), scale: scale);
  }

  late final HandWords _words = HandWords(rows.single);

  /// What's only a little longer than a line is somewhat smaller on it.
  static const _over = 1.1;

  /// How many lines with [room] for so much it takes, as large as it was written.
  int linesOn(double room) =>
      rows.length != 1 ? rows.length : math.max(1, _words.within(room * _over).rows);

  final Map<String, Hand> _spread = {};

  /// One line of it over as many as it takes, [most] at the most; also how large it is there:
  /// smaller only where those aren't enough.
  ({Hand hand, double scale}) spread(double room, int most) {
    if (rows.length != 1) return (hand: this, scale: 1);
    var scale = 1.0;
    var wrap = _words.within(room * _over);
    while (wrap.rows > most && scale > 0.2) {
      scale *= 0.96;
      wrap = _words.within(room * _over / scale);
    }
    if (wrap.rows == 1) return (hand: this, scale: scale);
    final how = [for (final one in wrap.words) one.row].join(' ');
    return (hand: _spread[how] ??= Hand(_words.over(wrap)), scale: scale);
  }

  /// Without the empty rows below it; null when nothing is left.
  Hand? get kept {
    final last = rows.lastIndexWhere((row) => row.isNotEmpty);
    return last < 0
        ? null
        : last == rows.length - 1
        ? this
        : Hand(rows.sublist(0, last + 1));
  }

  /// In the colours that [change] makes of its own ones.
  Hand toned(Color Function(Color color) change) => Hand([
    for (final row in rows)
      [
        for (final one in row)
          one.color == ink || one.nib == Nib.marker ? one : one.coloured(change(one.color)),
      ],
  ]);

  // ------------------------------------------------------------------------- its lines ----

  /// [stroke] with only the points it takes to draw it again: there can be thousands of lines.
  static Stroke thinned(Stroke stroke) {
    final points = stroke.points;
    if (points.length < 3) return stroke;
    final keep = List.filled(points.length, false)
      ..first = true
      ..last = true;
    void part(int from, int to) {
      if (to - from < 2) return;
      var (far, at) = (0.0, from);
      for (var i = from + 1; i < to; i++) {
        final away = _fromLine(points[i], points[from], points[to]);
        if (away > far) (far, at) = (away, i);
      }
      // A long straight one keeps its middle, for how hard it was pressed there.
      if (far < 0.045 && (points[to] - points[from]).distance < 9) return;
      if (far < 0.045) at = (from + to) ~/ 2;
      keep[at] = true;
      part(from, at);
      part(at, to);
    }

    part(0, points.length - 1);
    List<T> those<T>(List<T> all) => [
      for (final (index, one) in all.indexed)
        if (keep[index]) one,
    ];
    return _with(stroke, those(points), switch (stroke.pressures) {
      final all? when all.length == points.length => those(all),
      _ => null,
    });
  }

  static double _fromLine(Offset point, Offset from, Offset to) {
    final way = to - from;
    final long = way.distanceSquared;
    if (long == 0) return (point - from).distance;
    final on = ((point - from).dx * way.dx + (point - from).dy * way.dy) / long;
    return (point - from - way * on.clamp(0, 1)).distance;
  }

  static Stroke _with(Stroke stroke, List<Offset> points, List<double>? pressures) => Stroke(
    nib: stroke.nib,
    color: stroke.color,
    size: stroke.size,
    points: points,
    pressures: pressures,
  );

  /// [stroke] to paint: round through its points. A finger presses the same everywhere.
  static Stroke full(Stroke stroke) {
    final points = stroke.points;
    final pressures = switch (stroke.pressures) {
      final all? when all.length == points.length => all,
      _ => List.filled(points.length, 0.5),
    };
    if (points.length < 3) return _with(stroke, points, pressures);
    final (line, press) = ([points.first], [pressures.first]);
    for (var i = 1; i < points.length; i++) {
      final (b, c) = (points[i - 1], points[i]);
      final (a, d) = (points[math.max(0, i - 2)], points[math.min(points.length - 1, i + 1)]);
      final steps = math.max(1, ((c - b).distance / 0.3).ceil());
      // No further than a third of the way, or it goes round where the points are far apart.
      Offset pull(Offset way) {
        final (long, most) = (way.distance / 6, (c - b).distance / 3);
        return long == 0 ? Offset.zero : way / 6 * math.min(1, most / long);
      }

      final (one, other) = (b + pull(c - a), c - pull(d - b));
      for (var step = 1; step <= steps; step++) {
        final t = step / steps, s = 1 - t;
        line.add(
          b * (s * s * s) + one * (3 * s * s * t) + other * (3 * s * t * t) + c * (t * t * t),
        );
        press.add(pressures[i - 1] * s + pressures[i] * t);
      }
    }
    return _with(stroke, line, press);
  }

  // ---------------------------------------------------------------------- as it's kept ----

  /// So many steps in a millimetre.
  static const _fine = 20.0;

  /// The same every time: there's much of it, and it's asked for often.
  late final Map<String, Object?> json = {
    'rows': [
      for (final row in rows) [for (final one in row) _told(one)],
    ],
  };

  /// Each point as how far it is from the one before, in whole steps.
  static Map<String, Object?> _told(Stroke one) {
    final points = <int>[];
    var (x, y) = (0, 0);
    for (final point in one.points) {
      final (nowX, nowY) = ((point.dx * _fine).round(), (point.dy * _fine).round());
      points.addAll([nowX - x, nowY - y]);
      (x, y) = (nowX, nowY);
    }
    return {
      'nib': one.nib.name,
      if (one.size != 1) 'size': (one.size * 100).round() / 100,
      if (one.color != ink) 'color': one.color.toARGB32(),
      'points': points,
      if (one.pressures case final all?)
        'press': [for (final press in all) (press * 9).round().clamp(0, 9)].join(),
    };
  }

  static Stroke? _stroke(Map<String, Object?> json) {
    final flat = (json['points']! as List<Object?>).cast<num>();
    final points = <Offset>[];
    var (x, y) = (0.0, 0.0);
    for (var i = 0; i + 1 < flat.length; i += 2) {
      x += flat[i];
      y += flat[i + 1];
      points.add(Offset(x / _fine, y / _fine));
    }
    if (points.isEmpty) return null;
    final press = json['press'] as String?;
    return Stroke(
      nib: Nib.values.asNameMap()[json['nib']] ?? Nib.pen,
      color: switch (json['color']) {
        final int color => Color(color),
        _ => ink,
      },
      size: (json['size'] as num?)?.toDouble() ?? 1,
      points: points,
      pressures: press == null || press.length != points.length
          ? null
          : [for (final one in press.codeUnits) (one - 0x30).clamp(0, 9) / 9],
    );
  }

  /// Whether the two are the same ink.
  static bool same(Hand? one, Hand? other) =>
      identical(one, other) || one != null && other != null && one._sum == other._sum;

  /// The same of two rows, at a glance: as many strokes, each from and to the same place.
  static bool alike(List<Stroke> one, List<Stroke> other) {
    if (identical(one, other)) return true;
    if (one.length != other.length) return false;
    bool near(Offset a, Offset b) => (a - b).distance < 0.06;
    for (final (index, a) in one.indexed) {
      final b = other[index];
      if (identical(a, b)) continue;
      if (a.points.length != b.points.length ||
          !near(a.points.first, b.points.first) ||
          !near(a.points.last, b.points.last)) {
        return false;
      }
    }
    return true;
  }
}

final _boxes = Expando<Rect>();

extension StrokeBox on Stroke {
  /// Its bounds, looked for once.
  Rect get box => _boxes[this] ??= bounds;
}

/// Which row each word is on, and how far it goes back to the left for that. [needs] is how far
/// the longest row goes.
typedef HandWrap = ({List<({int row, double back})> words, int rows, double needs});

/// A row of ink as words: between two of them there's nothing for a while.
class HandWords {
  HandWords(this.strokes) {
    final order = List.generate(strokes.length, (index) => index)
      ..sort((a, b) {
        final by = strokes[a].box.left.compareTo(strokes[b].box.left);
        return by == 0 ? a - b : by;
      });
    for (final index in order) {
      final box = strokes[index].box;
      if (all.isEmpty || box.left > all.last.to + _between) {
        all.add((from: box.left, to: box.right));
      } else if (box.right > all.last.to) {
        all.last = (from: all.last.from, to: box.right);
      }
      _of[index] = all.length - 1;
    }
  }

  static const _between = 1.5;

  final List<Stroke> strokes;

  /// From where to where each goes.
  final List<({double from, double to})> all = [];

  /// The word that each of the strokes is in.
  late final List<int> _of = List.filled(strokes.length, 0);
  int wordOf(int stroke) => _of[stroke];

  /// The stroke that was made first of [word].
  int firstOf(int word) => _of.indexOf(word);

  /// On as many rows as it takes for none to go further than [most].
  HandWrap within(double most) {
    final words = <({int row, double back})>[];
    var (row, left, back, needs) = (-1, 0.0, 0.0, 0.0);
    for (final (:from, :to) in all) {
      if (row < 0 || to - left > most) {
        left = from;
        back = ++row == 0 ? 0 : from;
      }
      words.add((row: row, back: back));
      needs = math.max(needs, to - back);
    }
    return (words: words, rows: row + 1, needs: needs);
  }

  /// The ink as [wrap] has it, each row in the order it was written.
  List<List<Stroke>> over(HandWrap wrap) {
    if (wrap.rows == 1) return [strokes];
    final rows = [for (var row = 0; row < wrap.rows; row++) <Stroke>[]];
    for (final (index, one) in strokes.indexed) {
      final (:row, :back) = wrap.words[_of[index]];
      rows[row].add(back == 0 ? one : one.shifted(Offset(-back, 0)));
    }
    return rows;
  }
}

/// The handwriting in planners as it's kept on this phone: each in a file of its own, read when
/// it's looked at. There can be thousands of lines, and what's planned is written down again at
/// every change: it only says which [Hand.mark] is where. The server is told all of it.
abstract final class Hands {
  static const _start = 'hand_';
  static final _name = RegExp(r'^hand_([0-9a-f]{20})\.json$');

  /// Where they're read from.
  static Directory? folder;

  static final Map<String, Hand> _all = {};

  /// The files that are there, by their path.
  static final Set<String> _there = {};

  static Hand? called(String mark) =>
      _name.hasMatch('$_start$mark.json') ? _all[mark] ??= Hand._called(mark) : null;

  static File _file(Directory folder, String mark) => File('${folder.path}/$_start$mark.json');

  static String _add(Hand hand) {
    if (hand._mark == null && (_all[hand._sum]?.rows.isEmpty ?? true)) _all[hand._sum] = hand;
    return hand._sum;
  }

  static List<List<Stroke>>? _read(String mark) {
    try {
      return Hand.read(jsonDecode(_file(folder!, mark).readAsStringSync()))?.rows;
    } on Object {
      return null;
    }
  }

  /// Writes those called [marks] down in [folder], if they aren't there. Before what says that
  /// they are.
  static Future<void> keep(Directory folder, Iterable<String> marks) async {
    for (final mark in marks) {
      final file = _file(folder, mark);
      if (_there.contains(file.path)) continue;
      if (!file.existsSync()) {
        final hand = _all[mark];
        if (hand == null || hand.rows.isEmpty) continue;
        final beside = File('${file.path}.new');
        await beside.writeAsString(jsonEncode(hand.json), flush: true);
        await beside.rename(file.path);
      }
      _there.add(file.path);
    }
  }

  /// [data] for the server: with the lines themselves. Null when those are lost here: then it's
  /// the server that has them.
  static Map<String, Object?>? whole(Map<String, Object?> data) {
    final mark = data['hand'];
    if (mark is! String) return data;
    final hand = called(mark);
    return hand == null || hand.rows.isEmpty ? null : {...data, 'hand': hand.json};
  }

  /// Throws away what of [names], the files in [folder], isn't one of [used] any more.
  static Future<void> clear(Directory folder, Iterable<String> names, Set<String> used) async {
    for (final name in names) {
      final mark = _name.firstMatch(name)?[1];
      if (mark == null || used.contains(mark)) continue;
      final file = _file(folder, mark);
      _there.remove(file.path);
      await file.delete().then<void>((_) {}).onError((_, _) {});
    }
  }

  static bool isOne(String name) => name.startsWith(_start);
}

/// Where a row of handwriting is in the box of the words it stands for, its middle at zero: its
/// beginning, and how many times as large it is there as on a line of [Hand.high].
typedef HandRow = ({Offset at, double scale});

/// The place of [row] in a box of [size], written in [style]; [wide] is how far it goes: what's
/// longer than there's room for is smaller, on the same foot.
HandRow handRow(WordStyle style, Size size, int row, {double wide = 0}) {
  final full = style.size * Hand.tall / Hand.high;
  final middle = -size.height / 2 + (row + 0.5) * style.size * style.rows;
  final top = middle - Hand.high * full / 2;
  final needs = wide * full;
  final fit = needs > size.width ? size.width / needs : 1.0;
  final left =
      -size.width / 2 +
      (size.width - needs * fit) *
          switch (style.align) {
            TextAlign.center => 0.5,
            TextAlign.right || TextAlign.end => 1,
            _ => 0,
          };
  return (at: Offset(left, top + Hand.foot * full * (1 - fit)), scale: full * fit);
}

/// How large the box of [hand] is in [style]: as wide as it, or [width].
Size handSize(Hand hand, WordStyle style, {double? width}) => Size(
  width ?? math.max(style.size, hand.width * style.size * Hand.tall / Hand.high + 0.6),
  math.max(1, hand.rows.length) * style.size * style.rows,
);
