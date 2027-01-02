import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/canvas/hand.dart';
import 'package:snailog_core/src/features/canvas/hand_lines.dart';
import 'package:snailog_core/src/features/canvas/hand_sheet.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/handwriting.dart';

/// Lines of handwriting on plain paper: nothing says where they are but the writing itself.
void main() {
  /// [text] as someone writes it on plain paper: [times] as large, [slope] further down for each
  /// millimetre, and with its line at [down].
  List<Stroke> free(
    String text, {
    int seed = 1,
    double times = 1,
    double slope = 0,
    double down = 0,
    double right = 0,
  }) => [
    for (final one in writtenRow(text, seed: seed))
      Stroke(
        nib: one.nib,
        color: one.color,
        size: one.size,
        points: [
          for (final at in one.points)
            Offset(
              right + at.dx * times,
              down + Hand.foot + (at.dy - Hand.foot + at.dx * slope) * times,
            ),
        ],
      ),
  ];

  List<int> counts(List<InkLine> lines) => [for (final one in lines) one.strokes.length];

  Stroke line(List<double> points) => Stroke(
    nib: Nib.pen,
    color: const Color(0xFF000000),
    size: 0.75,
    points: [for (var i = 0; i < points.length; i += 2) Offset(points[i], points[i + 1])],
  );

  test('large, small, slanted or close together: every letter is on its own line', () {
    const texts = [
      'Beli pakan siput',
      'rapat tim jam dua',
      'susu',
      'Telepon ibu',
      'BELI KERTAS',
      '08.30',
      'yoga pagi',
      'Kirim paket ke kantor pos',
      'panjang sekali sampai',
      'turun ke bawah karena',
      'nasi',
    ];
    final dice = math.Random(5);
    var wrong = 0;
    const runs = 800;
    for (var run = 0; run < runs; run++) {
      final count = 1 + dice.nextInt(4);
      final times = 0.5 + dice.nextDouble() * 1.8;
      final slope = (dice.nextDouble() - 0.5) * 0.2;
      final apart = const [9.5, 11.0, 13.0, 16.0][dice.nextInt(4)];
      // Some put all dots when the rest is there.
      final dotsLast = dice.nextInt(3) == 0;
      final (strokes, late) = (<(Stroke, int)>[], <(Stroke, int)>[]);
      for (var row = 0; row < count; row++) {
        final all = free(
          texts[dice.nextInt(texts.length)],
          seed: run * 7 + row,
          times: times,
          slope: slope,
          down: (row * apart + dice.nextDouble() * 0.8) * times,
          right: dice.nextDouble() * 6,
        );
        for (final one in all) {
          (dotsLast && one.box.height < 1.2 * times ? late : strokes).add((one, row));
        }
      }
      strokes.addAll(late);
      final lines = linesIn([for (final (one, _) in strokes) one]);
      final got = List.filled(strokes.length, -1);
      for (final (index, line) in lines.indexed) {
        for (final one in line.strokes) {
          got[one] = index;
        }
      }
      if ('$got' != '${[for (final (_, row) in strokes) row]}') wrong++;
    }
    expect(wrong, lessThan(runs * 0.015));
  });

  test('a dot, a comma, a tail and the bar of a T stay with their letter', () {
    const high = Hand.high;
    final strokes = [
      // "ly," on the first line: a tail and a comma far below it.
      line([2, 1, 2, 9.4]),
      line([5, 5, 8, 9.4]),
      line([11, 5, 6, 14]),
      line([13, 9, 12.4, 11.6]),
      // "Ti" on the second: the bar, and the dot of the i.
      line([1, high + 1, 6, high + 1.2]),
      line([3.5, high + 1.2, 3.5, high + 9.6]),
      line([8, high + 5, 8, high + 9.6]),
      line([8, high + 2.6, 8.2, high + 2.9]),
      line([12, high + 5, 12, high + 9.6]),
      // A comma at the end of it.
      line([14, high + 9.2, 13.6, high + 11.4]),
    ];
    expect(counts(linesIn(strokes)), [4, 6]);
  });

  test('the parts of one sign are one line, as in Chinese and Japanese', () {
    // 三, 音 and 二 beside each other, and a second line with 国 and 三.
    List<Stroke> at(double x, double y, List<List<double>> lines) => [
      for (final one in lines)
        line([for (final (i, value) in one.indexed) value + (i.isEven ? x : y)]),
    ];
    const three = [
      [1.0, 1.0, 7.0, 1.0],
      [1.5, 4.0, 6.5, 4.0],
      [0.5, 7.5, 7.5, 7.5],
    ];
    const sound = [
      [4.0, 0.0, 4.0, 1.0],
      [1.0, 1.3, 7.0, 1.3],
      [2.5, 1.6, 3.0, 3.0],
      [5.5, 1.6, 5.0, 3.0],
      [0.5, 3.4, 7.5, 3.4],
      [2.0, 4.4, 2.0, 8.0],
      [2.0, 4.4, 6.0, 4.4, 6.0, 8.0],
      [2.0, 6.1, 6.0, 6.1],
      [2.0, 7.9, 6.0, 7.9],
    ];
    const two = [
      [1.5, 1.8, 6.5, 1.8],
      [0.5, 7.0, 7.5, 7.0],
    ];
    const land = [
      [0.5, 0.5, 0.5, 8.0],
      [0.5, 0.5, 7.5, 0.5, 7.5, 8.0],
      [2.0, 2.4, 6.0, 2.4],
      [4.0, 2.4, 4.0, 6.4],
      [2.2, 4.2, 5.8, 4.2],
      [1.8, 6.4, 6.2, 6.4],
      [5.0, 5.0, 5.6, 5.6],
      [0.5, 7.9, 7.5, 7.9],
    ];
    final first = [...at(0, 1, three), ...at(9, 1, sound), ...at(18, 1, two), ...at(27, 1, sound)];
    final second = [...at(0, 12, land), ...at(9, 12, three), ...at(18, 12, sound)];
    final lines = linesIn([...first, ...second], square: true);
    expect(counts(lines), [first.length, second.length]);
    // They fill their line.
    final sheet = HandSheet(60, square: true);
    final row = sheet.rowsOf(first).single.ink;
    final box = row.map((one) => one.box).reduce((a, b) => a.expandToInclude(b));
    expect(box.height, inInclusiveRange(7, 10));
    expect(box.top, greaterThan(0));
    expect(box.bottom, lessThan(Hand.high));
  });

  test('however large and wherever someone writes, it’s the same in the planner', () {
    final sheet = HandSheet(60);
    Rect inked(List<Stroke> strokes) =>
        sheet.joined(strokes).map((one) => one.box).reduce((a, b) => a.expandToInclude(b));
    final plain = inked(free('Beli pakan'));
    for (final (times, slope, down, right) in const [
      (2.1, 0.0, 3.0, 2.0),
      (0.55, 0.0, 12.0, 20.0),
      (1.3, 0.09, 0.0, 1.0),
      (1.3, -0.09, 9.0, 1.0),
    ]) {
      final box = inked(free('Beli pakan', times: times, slope: slope, down: down, right: right));
      expect(box.left, closeTo(HandSheet.edge, 0.4));
      expect(box.height, closeTo(plain.height, 1.7), reason: '$times $slope');
      expect(box.width, closeTo(plain.width, plain.width * 0.15), reason: '$times $slope');
      expect(box.bottom, closeTo(plain.bottom, 0.9), reason: '$times $slope');
      expect(box.top, greaterThan(-1));
      expect(box.bottom, lessThan(Hand.high + 1));
    }
    // Words without anything that goes up are as large as others.
    double high(String text) {
      final box = inked(free(text));
      return box.height;
    }

    expect(high('susu'), closeTo(3.1, 1));
    expect(high('08.30'), inInclusiveRange(3.5, 6));
    // Somebody who writes large: that's known after a while, and then no word of theirs is taken
    // for capitals.
    final large = free('Beli pakan siput', times: 2.2);
    final seen = sheet.lettersIn(large)!;
    expect(seen, closeTo(3.3 * 2.2, 1.2));
    final theirs = HandSheet(60, usual: seen);
    final box = theirs
        .joined(free('susu', times: 2.2))
        .map((one) => one.box)
        .reduce((a, b) => a.expandToInclude(b));
    expect(box.height, closeTo(3.1, 1));
  });

  test('a drawing, a dot or a single line is taken as it is', () {
    final sheet = HandSheet(60);
    for (final strokes in [
      [
        line([5, 5, 5.1, 5.1]),
      ],
      [
        line([5, 5, 25, 5]),
      ],
      [
        line([5, 2, 5, 25]),
      ],
      [
        line([5, 2, 20, 3, 22, 20, 6, 22, 5, 2]),
        line([10, 8, 10.2, 8.1]),
        line([16, 8, 16.2, 8.1]),
        line([9, 15, 13, 18, 18, 15]),
      ],
    ]) {
      final row = sheet.joined(strokes);
      expect(row, hasLength(strokes.length));
      for (final one in row) {
        expect(one.box.top, greaterThan(-1));
        expect(one.box.bottom, lessThan(Hand.high + 1));
      }
    }
  });
}
