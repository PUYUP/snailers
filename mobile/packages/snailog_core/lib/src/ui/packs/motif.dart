import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// One shape of a [Motif]: an SVG path, filled, or drawn with a [line] that wide.
class MotifShape {
  const MotifShape(
    this.path, {
    this.color,
    this.line = 0,
    this.flat = false,
    this.evenOdd = false,
    this.opacity = 1,
    this.turns = const [0],
    this.around = const Offset(12, 12),
  });

  final String path;

  /// Null: the ink of the tape.
  final Color? color;
  final double line;

  /// Its line ends straight, so the next one in the pattern joins it.
  final bool flat;
  final bool evenOdd;
  final double opacity;

  /// Drawn once for each, turned this many degrees [around] a point: the petals of a flower.
  final List<double> turns;
  final Offset around;

  Path _drawn() {
    final one = svgPath(path)..fillType = evenOdd ? PathFillType.evenOdd : PathFillType.nonZero;
    if (turns case [0]) return one;
    final all = Path()..fillType = one.fillType;
    for (final turn in turns) {
      all.addPath(one, Offset.zero, matrix4: _turned(turn * math.pi / 180, around));
    }
    return all;
  }

  Paint _paint(Color ink, [double scale = 1]) {
    final color = this.color ?? ink;
    final paint = Paint()
      ..isAntiAlias = true
      ..color = color.withValues(alpha: color.a * opacity);
    if (line > 0) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = line * scale
        ..strokeCap = flat ? StrokeCap.butt : StrokeCap.round
        ..strokeJoin = flat ? StrokeJoin.miter : StrokeJoin.round;
    }
    return paint;
  }

  static Float64List _turned(double angle, Offset c) {
    final (cos, sin) = (math.cos(angle), math.sin(angle));
    return Float64List.fromList([
      cos, sin, 0, 0, //
      -sin, cos, 0, 0, //
      0, 0, 1, 0, //
      c.dx - c.dx * cos + c.dy * sin, c.dy - c.dx * sin - c.dy * cos, 0, 1,
    ]);
  }
}

/// A small drawing in a box of [size] × [size], printed over and over on washi or paper.
class Motif {
  const Motif(this.shapes);

  static const size = 24.0;

  final List<MotifShape> shapes;

  static final _paths = Map<Motif, List<Path>>.identity();

  List<Path> get _drawn => _paths[this] ??= [for (final shape in shapes) shape._drawn()];

  void paint(Canvas canvas, Color ink) {
    final paths = _drawn;
    for (final (index, shape) in shapes.indexed) {
      canvas.drawPath(paths[index], shape._paint(ink));
    }
  }

  /// At each of [places], [scale] times as large: a whole sheet of paper takes no more
  /// drawing than one of them.
  void paintAll(Canvas canvas, Color ink, Iterable<Offset> places, double scale) {
    final paths = _drawn;
    for (final (index, shape) in shapes.indexed) {
      final all = Path()..fillType = paths[index].fillType;
      for (final Offset(:dx, :dy) in places) {
        all.addPath(
          paths[index],
          Offset.zero,
          matrix4: Float64List.fromList([
            scale, 0, 0, 0, //
            0, scale, 0, 0, //
            0, 0, 1, 0, //
            dx, dy, 0, 1,
          ]),
        );
      }
      canvas.drawPath(all, shape._paint(ink, scale));
    }
  }
}

final _parts = RegExp(r'[A-Za-z]|-?(?:\d*\.\d+|\d+)');

/// The path that [d] of an SVG describes. All of it but `T`, which no motif needs.
Path svgPath(String d) {
  final parts = [for (final match in _parts.allMatches(d)) match[0]!];
  final path = Path();
  var at = Offset.zero;
  var start = Offset.zero;
  Offset? bend; // the last control point, which `S` carries on from
  var next = 0;
  double number() => double.parse(parts[next++]);

  var command = '';
  while (next < parts.length) {
    if (double.tryParse(parts[next]) == null) {
      command = parts[next++];
    } else if (command case 'M' || 'm') {
      command = command == 'M' ? 'L' : 'l'; // more points after a move are lines
    }
    final from = command == command.toLowerCase() ? at : Offset.zero;
    Offset point() => from + Offset(number(), number());
    Offset? bent;
    switch (command.toUpperCase()) {
      case 'M':
        start = at = point();
        path.moveTo(at.dx, at.dy);
      case 'L':
        at = point();
        path.lineTo(at.dx, at.dy);
      case 'H':
        at = Offset(from.dx + number(), at.dy);
        path.lineTo(at.dx, at.dy);
      case 'V':
        at = Offset(at.dx, from.dy + number());
        path.lineTo(at.dx, at.dy);
      case 'C' || 'S':
        final a = command.toUpperCase() == 'C' ? point() : at * 2 - (bend ?? at);
        final b = bent = point();
        at = point();
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, at.dx, at.dy);
      case 'Q':
        final a = point();
        at = point();
        path.quadraticBezierTo(a.dx, a.dy, at.dx, at.dy);
      case 'A':
        final radius = Radius.elliptical(number(), number());
        final turn = number();
        final (large, clockwise) = (number() != 0, number() != 0);
        at = point();
        path.arcToPoint(at, radius: radius, rotation: turn, largeArc: large, clockwise: clockwise);
      case 'Z':
        at = start;
        path.close();
      default:
        throw FormatException('Unknown command in a path', d);
    }
    bend = bent;
  }
  return path;
}
