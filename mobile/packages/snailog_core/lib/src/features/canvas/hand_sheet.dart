/// Where someone writes with a phone in hand: rows of paper below each other, as wide as the
/// screen, that stay where they are. What's on them is one line in the planner, or a note.
library;

import 'dart:math' as math;
import 'dart:ui';

import 'hand.dart';
import 'things.dart';

/// Ink on a sheet is in millimetres of a line that's [Hand.high], each row that much below the one
/// before. On which of them a stroke is isn't kept anywhere: it shows.
class HandSheet {
  HandSheet(this.room, {this._ends = const {}, this._gaps = const {}});

  /// How far a row goes.
  final double room;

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
  }) {
    final strokes = <Stroke>[];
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
          strokes.add(way == Offset.zero ? one : one.shifted(way));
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
      sheet: HandSheet(room, ends: ends, gaps: gaps),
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
  List<List<Stroke>> _rows = const [];
  List<List<int>> _which = const [];

  /// [strokes] row by row, each as if it were the first one; empty ones between them as well.
  List<List<Stroke>> rowsOf(List<Stroke> strokes) {
    if (identical(strokes, _last)) return _rows;
    final on = rowsIn(strokes);
    final count = on.fold(-1, math.max) + 1;
    final rows = [for (var row = 0; row < count; row++) <Stroke>[]];
    final which = [for (var row = 0; row < count; row++) <int>[]];
    for (final (index, one) in strokes.indexed) {
      final row = on[index];
      rows[row].add(row == 0 ? one : one.shifted(Offset(0, -row * Hand.high)));
      which[row].add(index);
    }
    _last = strokes;
    _which = which;
    return _rows = rows;
  }

  /// The last row that has anything; -1 for none.
  int lastOf(List<Stroke> strokes) => rowsOf(strokes).length - 1;

  /// How much of [row] is written on: 0 to 1.
  double filled(List<Stroke> strokes, int row) =>
      Hand.widthOf(rowsOf(strokes).elementAtOrNull(row) ?? const []) / room;

  /// The row that was written on last; 0 when nothing is.
  int rowNow(List<Stroke> strokes) {
    if (strokes.isEmpty) return 0;
    rowsOf(strokes);
    return _which.indexWhere((row) => row.isNotEmpty && row.last == strokes.length - 1);
  }

  /// [strokes] without those on [row].
  List<Stroke> without(List<Stroke> strokes, int row) {
    rowsOf(strokes);
    final those = {...?_which.elementAtOrNull(row)};
    return [
      for (final (index, one) in strokes.indexed)
        if (!those.contains(index)) one,
    ];
  }

  /// The row of each of [strokes]. A dot, a comma or the bar of a T near the edge of one belongs
  /// to the letter it's at, which can be on the other side of that.
  static List<int> rowsIn(List<Stroke> strokes) {
    final boxes = [for (final one in strokes) one.box];
    final rows = [for (final box in boxes) math.max(0, (box.center.dy / Hand.high).floor())];
    double down(int index) => boxes[index].center.dy - rows[index] * Hand.high;
    bool isSure(int index) =>
        boxes[index].height > 6 ||
        down(index) >= (rows[index] == 0 ? -99 : 3.4) && down(index) < 11;
    final sure = [
      for (var index = 0; index < strokes.length; index++)
        if (isSure(index)) index,
    ];
    if (sure.length == strokes.length) return rows;
    final settled = [...rows];
    for (var index = 0; index < strokes.length; index++) {
      if (isSure(index)) continue;
      final box = boxes[index];
      // How far the nearest letter of a row is: beside it, and in time.
      double away(int row) {
        var least = double.infinity;
        for (final other in sure) {
          if (rows[other] != row) continue;
          final beside = math.max(
            0.0,
            math.max(boxes[other].left - box.right, box.left - boxes[other].right),
          );
          least = math.min(least, beside + 0.8 * math.min(12, (index - other).abs()));
        }
        return least;
      }

      final up = down(index) < 6;
      final other = rows[index] + (up ? -1 : 1);
      // And how far over the edge it would be.
      final over = up ? down(index) : Hand.high - down(index);
      if (away(other) + over < math.min(9, away(rows[index]))) settled[index] = other;
    }
    return settled;
  }

  // ----------------------------------------------------------------- in the planner ----

  /// All of [strokes] on one line: what's on a row comes after what's on the one above it.
  List<Stroke> joined(List<Stroke> strokes) {
    final all = <Stroke>[];
    double? end;
    for (final (index, row) in rowsOf(strokes).indexed) {
      if (row.isEmpty) continue;
      final from = _startOf(row);
      final back = end != null
          ? from - end - (_gaps[index - 1] ?? gap)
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

  /// Whether what's on the row below [row] goes on with the same line.
  bool _goesOn(List<List<Stroke>> rows, int row) =>
      !_ends.contains(row) &&
      rows[row].isNotEmpty &&
      rows[row + 1].isNotEmpty &&
      // Nobody writes up to the very edge.
      (_gaps.containsKey(row) || _isFull(rows[row], rows[row + 1], room - 6));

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
      final (line, from) = ([...rows[row]], List.filled(rows[row].length, row, growable: true));
      final begins = row;
      while (row + 1 < rows.length && _goesOn(rows, row)) {
        final next = rows[row + 1];
        final back = _startOf(next) - Hand.widthOf(line) - (_gaps[row] ?? gap);
        line.addAll([for (final one in next) one.shifted(Offset(-back, 0))]);
        from.addAll(List.filled(next.length, ++row));
      }
      lines.add((words: HandWords(row == begins ? rows[row] : line), begins: begins, from: from));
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
