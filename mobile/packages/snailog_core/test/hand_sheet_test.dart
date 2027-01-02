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

  double startOf(List<Stroke> row) =>
      row.map((one) => one.box.left).reduce((a, b) => a < b ? a : b);

  test('rows of a sheet are one line in the planner, in the order they were written', () {
    final (one, two) = (writtenRow('Beli pakan'), writtenRow('siput', seed: 3));
    final sheet = HandSheet(60);
    final strokes = [...one, ...down(two, 1, right: 4)];
    expect(sheet.rowsOf(strokes).map((row) => row.ink.length), [one.length, two.length]);
    final joined = sheet.joined(strokes);
    expect(joined, hasLength(strokes.length));
    final second = joined.sublist(one.length);
    expect(
      startOf(second) - Hand.widthOf(joined.sublist(0, one.length)),
      closeTo(HandSheet.gap, 0.01),
    );
    // All on the height of one line.
    expect(joined.every((one) => one.box.top > -3 && one.box.bottom < Hand.high + 3), isTrue);
    // It begins where the planner's line does, also when someone began in the middle of the sheet.
    final late = sheet.joined(down(two, 1, right: 30));
    expect(startOf(late), closeTo(HandSheet.edge, 0.3));
    expect(sheet.joined(const []), isEmpty);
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
    for (final (ink: one, which: _, line: _, from: _, end: _) in rows) {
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
    final widths = [for (final row in sheet.rowsOf(strokes)) Hand.widthOf(row.ink)];
    expect(widths[2], lessThan(30));
    final (rows: wide, :starts) = sheet.flowed(strokes, least: 3, roomFor: (_) => 400);
    expect(wide.length, lessThan(rows.length));
    expect(wide.expand((row) => row), hasLength(strokes.length));
    expect(starts.first, 0);
    // "Besok" begins a line of its own: there was room after "sore".
    expect(starts, contains(3));
    // With less room it's over more rows, and with more of them there's more room.
    final (rows: close, starts: _) = sheet.flowed(strokes, least: 2, roomFor: (rows) => rows * 20);
    expect(close.length, inInclusiveRange(3, 4));
    for (final row in close) {
      expect(Hand.widthOf(row), lessThan(4 * 20 + 0.1));
    }
    expect(close.expand((row) => row), hasLength(strokes.length));
    // An empty row between two stays.
    final apart = [...writtenRow('Beli pakan'), ...down(writtenRow('Besok jemur'), 2)];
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

  test('what was there stays as it was, whatever is written beside or below it', () {
    final row = writtenRow('Beli pakan siput dan pasir');
    final laid = HandSheet.of([row], 60);
    expect(laid.sheet.rowsOf(laid.strokes), hasLength(2));
    // Much larger than what's there, and a little askew.
    final more = [
      for (final one in writtenRow('halus', seed: 4))
        Stroke(
          nib: one.nib,
          color: one.color,
          size: one.size,
          points: [
            for (final at in one.points) Offset(3 + at.dx * 1.8, 24 + at.dy * 1.8 + at.dx * 0.1),
          ],
        ),
    ];
    final all = [...laid.strokes, ...more];
    expect(laid.sheet.rowsOf(all).map((one) => one.ink.length).last, more.length);
    final joined = laid.sheet.joined(all);
    final before = joined.sublist(0, row.length);
    for (final (index, one) in before.indexed) {
      expect((one.points.first - row[index].points.first).distance, lessThan(0.3));
    }
    final words = joined.sublist(row.length);
    final box = words.map((one) => one.box).reduce((a, b) => a.expandToInclude(b));
    expect(box.top, greaterThan(-1));
    expect(box.bottom, lessThan(Hand.high + 1));
    expect(startOf(words) - Hand.widthOf(before), closeTo(HandSheet.gap, 0.01));
    // And there's room below it, for a line that's as large.
    expect(laid.sheet.endOf(all), greaterThan(more.last.box.bottom));
    expect(laid.sheet.highOf(all), greaterThan(Hand.high * 1.4));
    expect(laid.sheet.endOf(const []), 0);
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
