/// Where someone writes with a phone in hand: plain paper as wide as the screen, that stays where
/// it is. What's on it is one line in the planner, or a note.
library;

import 'dart:math' as math;
import 'dart:ui';

import 'hand.dart';
import 'hand_lines.dart';
import 'things.dart';

/// A row of what's on a sheet, as it is in the planner: [ink] is what's on it, from [from] on the
/// sheet to [end]. Without [line] nothing is written there.
typedef SheetRow = ({List<Stroke> ink, List<int> which, InkLine? line, double from, double end});

/// Ink on a sheet is in millimetres of a line that's [Hand.high]. What was there before lies on
/// rows that are so far apart; what's written is where somebody wants it, as large as they want,
/// and which row it's on is found out from that.
class HandSheet {
  HandSheet(
    this.room, {
    this.square = false,
    this.usual = usualHigh,
    this._ends = const {},
    this._gaps = const {},
    this._known = const {},
  });

  /// How far a row goes.
  final double room;

  /// Letters are as high as they're wide: see [linesIn].
  final bool square;
  static bool isSquare(String language) =>
      const {'zh', 'ja', 'ko'}.contains(language.split('-').first);

  /// How high the small letters are of who writes here.
  final double usual;

  /// The row of each stroke that was there before.
  final Map<Stroke, int> _known;

  /// Rows after which another line begins, also when there was room for more; and how far the
  /// words below the others were from those, where they're on one line. Of ink that was there
  /// before; of what's written here it's seen by how full a row is.
  final Set<int> _ends;
  final Map<int, double> _gaps;

  /// Between a word at the end of a row and the one below it, once they're beside each other.
  static const gap = 3.2;

  /// Where the first word begins.
  static const edge = 0.8;

  /// [rows] as they're in the planner, on a sheet with [room]: what's too long goes on below it.
  /// For a note [page] says how far its rows go there: a full one goes on in the next.
  /// [starts] has the row of the sheet that each begins on, and [needs] how far it all goes: more
  /// than [room] when one word is longer than that.
  static ({HandSheet sheet, List<Stroke> strokes, List<int> starts, double needs}) of(
    List<List<Stroke>> rows,
    double room, {
    double? page,
    bool square = false,
    double usual = usualHigh,
  }) {
    final strokes = <Stroke>[];
    final known = Map<Stroke, int>.identity();
    final (ends, gaps, starts) = (<int>{}, <int, double>{}, <int>[]);
    var (at, needs) = (0, 0.0);
    for (final (index, row) in rows.indexed) {
      starts.add(at);
      if (row.isNotEmpty) {
        final words = HandWords(row);
        final first = words.all.first.from;
        // From the middle of its line on: here it begins on the left.
        var back = first < 0 || first > room * 0.25 ? first - edge : 0.0;
        final by = <Offset>[];
        for (final (index, (:from, :to)) in words.all.indexed) {
          if (index > 0 && to - back > room) {
            gaps[at++] = from - words.all[index - 1].to;
            back = from - edge;
          }
          by.add(Offset(-back, at * Hand.high));
          needs = math.max(needs, to - back);
        }
        for (final (index, one) in row.indexed) {
          final way = by[words.wordOf(index)];
          final laid = way == Offset.zero ? one : one.shifted(way);
          strokes.add(laid);
          known[laid] = (way.dy / Hand.high).round();
        }
      }
      final next = rows.elementAtOrNull(index + 1);
      if (next != null) {
        if (page != null && _isFull(row, next, page - 2)) {
          gaps[at] = gap;
        } else {
          ends.add(at);
        }
      }
      at++;
    }
    return (
      sheet: HandSheet(room, square: square, usual: usual, ends: ends, gaps: gaps, known: known),
      strokes: strokes,
      starts: starts,
      needs: needs,
    );
  }

  /// Whether the first word of [next] had no room any more after [row].
  static bool _isFull(List<Stroke> row, List<Stroke> next, double room) {
    if (row.isEmpty || next.isEmpty) return false;
    final (:from, :to) = HandWords(next).all.first;
    return Hand.widthOf(row) + gap + to - from > room;
  }

  // ---------------------------------------------------------------- which row it's on ----

  List<Stroke>? _last;
  List<SheetRow> _rows = const [];

  /// [strokes] row by row, each as it is on a line of the planner; empty ones between them as well.
  List<SheetRow> rowsOf(List<Stroke> strokes) {
    if (identical(strokes, _last)) return _rows;
    final lines = linesIn(strokes, known: _known, square: square, usual: usual);
    final rows = <SheetRow>[];
    InkLine? before;
    // They all begin as far from the side, but for one that's clearly further in.
    final side = lines.fold(room, (least, one) => math.min(least, one.box.left));
    for (final line in lines) {
      final high = before?.high ?? line.high;
      // Of what was there before it's known how many empty ones are above it.
      final apart = before == null
          ? (line.known ?? 0)
          : ((line.base - before.base) / high - 0.8).floor().clamp(0, 3);
      final top = before?.end ?? 0;
      for (var row = 0; row < apart; row++) {
        rows.add((
          ink: const [],
          which: const [],
          line: null,
          from: top + row * high,
          end: top + (row + 1) * high,
        ));
      }
      final known = line.known;
      final further = (line.box.left - side) * line.scale;
      rows.add((
        ink: [
          for (final index in line.strokes)
            known == null
                ? straightened(strokes[index], line, edge + (further > 5 ? further : 0))
                : known == 0
                ? strokes[index]
                : strokes[index].shifted(Offset(0, -known * Hand.high)),
        ],
        which: line.strokes,
        line: line,
        from: line.top,
        end: line.end,
      ));
      before = line;
    }
    _last = strokes;
    return _rows = rows;
  }

  /// The last row that has anything; -1 for none.
  int lastOf(List<Stroke> strokes) => rowsOf(strokes).length - 1;

  /// How much of [row] is written on: 0 to 1.
  double filled(List<Stroke> strokes, int row) =>
      (rowsOf(strokes).elementAtOrNull(row)?.line?.box.right ?? 0) / room;

  /// Where there's room again below all that's written, and how high another line is there.
  double endOf(List<Stroke> strokes) => rowsOf(strokes).lastOrNull?.end ?? 0;
  double highOf(List<Stroke> strokes) => rowsOf(strokes).lastOrNull?.line?.high ?? Hand.high;

  /// How high small letters are in what was written here; null where that isn't clear.
  double? lettersIn(List<Stroke> strokes) {
    final all = [for (final row in rowsOf(strokes)) ?row.line?.letters];
    return all.isEmpty ? null : all.reduce((a, b) => a + b) / all.length;
  }

  /// A sheet like this one, without what was there before.
  HandSheet get fresh => HandSheet(room, square: square, usual: usual);

  /// The row that was written on last; 0 when nothing is.
  int rowNow(List<Stroke> strokes) => strokes.isEmpty
      ? 0
      : rowsOf(strokes).indexWhere((row) => row.which.contains(strokes.length - 1));

  /// [strokes] without those on [row].
  List<Stroke> without(List<Stroke> strokes, int row) {
    final those = {...?rowsOf(strokes).elementAtOrNull(row)?.which};
    return [
      for (final (index, one) in strokes.indexed)
        if (!those.contains(index)) one,
    ];
  }

  // ----------------------------------------------------------------- in the planner ----

  /// All of [strokes] on one line: what's on a row comes after what's on the one above it.
  List<Stroke> joined(List<Stroke> strokes) {
    final all = <Stroke>[];
    double? end;
    final rows = rowsOf(strokes);
    for (final (index, (ink: row, line: _, which: _, from: _, end: _)) in rows.indexed) {
      if (row.isEmpty) continue;
      final from = _startOf(row);
      final back = end != null
          ? from - end - _between(rows, index - 1)
          : from < 0 || from > edge
          ? from - edge
          : 0.0;
      all.addAll(back == 0 ? row : [for (final one in row) one.shifted(Offset(-back, 0))]);
      end = Hand.widthOf(row) - back;
    }
    return all;
  }

  static double _startOf(List<Stroke> row) =>
      row.fold(double.infinity, (least, one) => math.min(least, one.box.left));

  /// The row that [row] was before, when the one below it is the next one of those as well.
  static int? _knownAt(List<SheetRow> rows, int row) {
    if (row < 0) return null;
    final (one, next) = (rows[row].line?.known, rows[row + 1].line?.known);
    return one != null && next == one + 1 ? one : null;
  }

  /// How far what's on the row below [row] is from the end of that, once they're on one line.
  double _between(List<SheetRow> rows, int row) => _gaps[_knownAt(rows, row)] ?? gap;

  /// Whether what's on the row below [row] goes on with the same line.
  bool _goesOn(List<SheetRow> rows, int row) {
    final (one, next) = (rows[row], rows[row + 1]);
    final (line, below) = (one.line, next.line);
    if (line == null || below == null) return false;
    final known = _knownAt(rows, row);
    if (known != null) {
      return !_ends.contains(known) &&
          (_gaps.containsKey(known) || _isFull(one.ink, next.ink, room - 6));
    }
    // Its first word had no room any more: nobody writes up to the very edge.
    final (:from, :to) = HandWords(next.ink).all.first;
    return line.box.right + gap / line.scale + (to - from) / below.scale > room * 0.9;
  }

  /// [strokes] as a note: a row that was full goes on in the next one, as far as there's room in
  /// the planner. That's what [roomFor] so many rows each of them has; there are [least] at least,
  /// and more of them are closer together. [starts] has the row of the sheet that each begins on.
  ({List<List<Stroke>> rows, List<int> starts}) flowed(
    List<Stroke> strokes, {
    required int least,
    required double Function(int rows) roomFor,
  }) {
    final rows = rowsOf(strokes);
    final lines = <({HandWords words, int begins, List<int> from})>[];
    for (var row = 0; row < rows.length; row++) {
      final (line, from) = (
        [...rows[row].ink],
        List.filled(rows[row].ink.length, row, growable: true),
      );
      final begins = row;
      while (row + 1 < rows.length && _goesOn(rows, row)) {
        final next = rows[row + 1].ink;
        final back = _startOf(next) - Hand.widthOf(line) - _between(rows, row);
        line.addAll([for (final one in next) one.shifted(Offset(-back, 0))]);
        from.addAll(List.filled(next.length, ++row));
      }
      lines.add((
        words: HandWords(row == begins ? rows[row].ink : line),
        begins: begins,
        from: from,
      ));
    }
    int rowsOn(List<HandWrap> wraps) => wraps.fold(0, (sum, one) => sum + math.max(1, one.rows));
    List<HandWrap>? closer;
    for (var count = math.max(1, least); ; count++) {
      final room = roomFor(count);
      var wraps = [for (final line in lines) line.words.within(room)];
      final needs = rowsOn(wraps);
      if (needs > count && count < Hand.mostRows) {
        closer = wraps;
        continue;
      }
      // With fewer rows than that there's less room again: then they're as many as these.
      if (closer != null && needs < count && rowsOn(closer) == count) wraps = closer;
      final (all, starts) = (<List<Stroke>>[], <int>[]);
      for (final (index, (:words, :begins, :from)) in lines.indexed) {
        if (words.strokes.isEmpty) {
          all.add(const []);
          starts.add(begins);
          continue;
        }
        final over = words.over(wraps[index]);
        all.addAll(over);
        for (var row = 0; row < over.length; row++) {
          final word = wraps[index].words.indexWhere((one) => one.row == row);
          starts.add(from[words.firstOf(word)]);
        }
      }
      return (rows: _atMost(all), starts: starts);
    }
  }

  /// What nobody has room for is at the end of the last row that's kept.
  static List<List<Stroke>> _atMost(List<List<Stroke>> rows) {
    if (rows.length <= Hand.mostRows) return rows;
    final last = <Stroke>[];
    for (final row in rows.skip(Hand.mostRows - 1)) {
      if (row.isEmpty) continue;
      final by = last.isEmpty ? 0.0 : Hand.widthOf(last) + gap - _startOf(row);
      last.addAll(by == 0 ? row : [for (final one in row) one.shifted(Offset(by, 0))]);
    }
    return [...rows.take(Hand.mostRows - 1), last];
  }
}
