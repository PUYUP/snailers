import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:snailog_core/src/features/canvas/hand.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

/// Each letter: how wide it is, and its lines; on a line of [Hand.high].
final _letters = {
  for (final MapEntry(:key, :value) in (jsonDecode(
    File('test/support/handwriting.json').readAsStringSync(),
  ) as Map<String, Object?>).entries)
    key: switch (value) {
      [final num wide, final List<Object?> lines] => (
        wide.toDouble(),
        [
          for (final line in lines)
            [for (final one in line! as List<Object?>) (one! as num).toDouble()],
        ],
      ),
      _ => throw StateError('letters'),
    },
};

/// [text] as if someone wrote it by hand, one row for each of its lines. Never twice quite the
/// same, but the same for the same [seed].
Hand written(
  String text, {
  Color color = const Color(0xFF27408B),
  Nib nib = Nib.pen,
  double size = 0.75,
  int seed = 1,
  bool pressed = false,
}) => Hand([
  for (final (row, line) in text.split('\n').indexed)
    writtenRow(line, color: color, nib: nib, size: size, seed: seed + row, pressed: pressed),
]);

List<Stroke> writtenRow(
  String text, {
  Color color = const Color(0xFF27408B),
  Nib nib = Nib.pen,
  double size = 0.75,
  int seed = 1,
  bool pressed = false,
}) {
  final dice = math.Random(seed * 7919 + text.length);
  double shake(double most) => (dice.nextDouble() - 0.5) * 2 * most;
  final strokes = <Stroke>[];
  var at = 0.4;
  for (final letter in text.split('')) {
    final (wide, lines) = _letters[letter] ?? (3.2, const <List<double>>[]);
    final (up, slant, large) = (shake(0.22), shake(0.05), 1 + shake(0.05));
    for (final line in lines) {
      final points = [
        for (var i = 0; i < line.length; i += 2)
          Offset(
            at + line[i] * large + (Hand.foot - line[i + 1]) * slant,
            Hand.foot + (line[i + 1] - Hand.foot) * large + up,
          ),
      ];
      strokes.add(
        Stroke(
          nib: nib,
          color: color,
          size: size,
          points: points,
          pressures: pressed
              ? [
                  for (var i = 0; i < points.length; i++)
                    0.35 + 0.4 * math.sin(math.pi * (i + 1) / (points.length + 1)),
                ]
              : null,
        ),
      );
    }
    at += wide * large + shake(0.1);
  }
  return strokes;
}
