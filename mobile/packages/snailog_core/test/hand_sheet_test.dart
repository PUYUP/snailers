import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/canvas/hand.dart';
import 'package:snailog_core/src/features/canvas/hand_sheet.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/handwriting.dart';

/// The sheet that's written on with a phone in hand, and what becomes of it in the planner.
void main() {
  List<Stroke> down(List<Stroke> row, int by, {double right = 0}) => [
    for (final one in row) one.shifted(Offset(right, by * Hand.high)),
  ];

  Stroke line(double x, double y, double toX, double toY) => Stroke(
    nib: Nib.pen,
    color: const Color(0xFF000000),
    size: 0.75,
    points: [Offset(x, y), Offset(toX, toY)],
  );

  double startOf(List<Stroke> row) =>
      row.map((one) => one.box.left).reduce((a, b) => a < b ? a : b);

  test('rows of a sheet are one line in the planner, in the order they were written', () {
    final (one, two) = (writtenRow('Beli pakan'), writtenRow('siput', seed: 3));
    final sheet = HandSheet(60);
    final strokes = [...one, ...down(two, 1, right: 4)];
    expect(sheet.rowsOf(strokes).map((row) => row.length), [one.length, two.length]);
    final joined = sheet.joined(strokes);
    expect(joined, hasLength(strokes.length));
    final second = joined.sublist(one.length);
    expect(startOf(second) - Hand.widthOf(one), closeTo(HandSheet.gap, 0.01));
    // All on the height of one line.
    expect(joined.every((one) => one.box.top > -3 && one.box.bottom < Hand.high + 3), isTrue);
    // It begins where the planner's line does, also when someone began in the middle of the sheet.
    final late = sheet.joined(down(two, 1, right: 30));
    expect(startOf(late), closeTo(HandSheet.edge, 0.01));
    expect(sheet.joined(one), one);
    expect(sheet.joined(const []), isEmpty);
  });

  test('a dot, a comma, a tail and the bar of a T stay with their letter', () {
    const high = Hand.high;
    final strokes = [
      // "y," on the first row: a tail and a comma far below it.
      line(2, 5, 5, 10),
      line(8, 5, 3, 16.5),
      line(10, 12.4, 9.4, 15),
      // "Ti" on the second: the bar above its edge, and the dot of the i too.
      line(1, high - 0.6, 6, high - 0.4),
      line(3.5, high + 0.2, 3.5, high + 10),
      line(8, high + 5, 8, high + 10),
      line(8, high - 0.5, 8.2, high - 0.2),
      line(12, high + 5, 12, high + 10),
      // A comma at the end of it, on the third.
      line(14, high * 2 + 0.2, 13.6, high * 2 + 1.4),
    ];
    expect(HandSheet.rowsIn(strokes), [0, 0, 0, 1, 1, 1, 1, 1, 1]);
    // Where there's nothing else a dash is where it is.
    expect(HandSheet.rowsIn([line(1, high + 1, 5, high + 1)]), [1]);
    expect(HandSheet.rowsIn([line(1, -2, 5, -2)]), [0]);
  });

  test('a long line goes on below, and back as it was', () {
    final row = writtenRow('Beli pakan siput dan pasir halus untuk akuarium');
    final wide = Hand.widthOf(row);
    final laid = HandSheet.of([row], 60);
    final sheet = laid.sheet;
    expect(laid.strokes, hasLength(row.length));
    expect(laid.needs, lessThan(60.1));
    final rows = sheet.rowsOf(laid.strokes);
    expect(rows.length, (wide / 60).ceil() + (wide % 60 > 50 ? 1 : 0));
    // No word is cut in two, and none is lost.
    for (final one in rows) {
      expect(Hand.widthOf(one), lessThan(60.1));
      expect(startOf(one), greaterThan(0));
    }
    final back = sheet.joined(laid.strokes);
    expect(Hand.widthOf(back), closeTo(wide, 0.5));
    // A word that's longer than the sheet says how much it needs.
    final long = HandSheet.of([writtenRow('Supercalifragilistic')], 20);
    expect(long.needs, greaterThan(20));
    final again = HandSheet.of([writtenRow('Supercalifragilistic')], long.needs + 0.1);
    expect(again.sheet.rowsOf(again.strokes), hasLength(1));
  });

  test('a note: full rows go on, short ones end', () {
    final sheet = HandSheet(60);
    final rows = ['Hari ini hujan', 'dari pagi ke', 'sore', 'Besok jemur', 'bonsai'];
    final strokes = [
      for (final (index, text) in rows.indexed) ...down(writtenRow(text, seed: index + 1), index),
    ];
    // As they're written: the first two reach the end of the sheet.
    final widths = [for (final row in sheet.rowsOf(strokes)) Hand.widthOf(row)];
    expect(widths[2], lessThan(30));
    final (rows: wide, :starts) = sheet.flowed(strokes, least: 3, roomFor: (_) => 400);
    expect(wide.length, lessThan(rows.length));
    expect(wide.expand((row) => row), hasLength(strokes.length));
    expect(starts.first, 0);
    // "Besok" begins a line of its own: there was room after "sore".
    expect(starts, contains(3));
    // With less room it's over more rows, and with more of them there's more room.
    final (rows: close, starts: _) = sheet.flowed(strokes, least: 2, roomFor: (rows) => rows * 20);
    // The page makes one that's a little too long smaller.
    expect(close, hasLength(3));
    for (final row in close) {
      expect(Hand.widthOf(row), lessThan(4 * 20 + 0.1));
    }
    expect(close.expand((row) => row), hasLength(strokes.length));
    // An empty row between two stays.
    final apart = [...writtenRow('Hill'), ...down(writtenRow('Till'), 2)];
    final (rows: three, starts: _) = sheet.flowed(apart, least: 3, roomFor: (_) => 400);
    expect(three.map((row) => row.isEmpty), [false, true, false]);
  });

  test('a note that’s opened again keeps its lines', () {
    final rows = [writtenRow('Hill'), const <Stroke>[], writtenRow('Beli pakan siput dan pasir')];
    final laid = HandSheet.of(rows, 60, page: 200);
    expect(laid.starts, [0, 1, 2]);
    final (rows: back, :starts) = laid.sheet.flowed(laid.strokes, least: 3, roomFor: (_) => 200);
    expect(back.map((row) => row.length), rows.map((row) => row.length));
    expect(starts, [0, 1, 2]);
    expect(Hand.widthOf(back.last), closeTo(Hand.widthOf(rows.last), 0.5));
  });

  test('which row was written on last, and the sheet without it', () {
    final sheet = HandSheet(60);
    final (one, two) = (writtenRow('Hill'), down(writtenRow('Till'), 1));
    expect(sheet.rowNow([...one, ...two]), 1);
    expect(sheet.rowNow([...two, ...one]), 0);
    expect(sheet.lastOf([...two, ...one]), 1);
    expect(sheet.without([...one, ...two], 1), one);
    expect(sheet.without([...one, ...two], 0), two);
    expect(sheet.lastOf(const []), -1);
  });
}
