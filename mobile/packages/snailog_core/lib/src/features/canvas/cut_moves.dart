import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'things.dart' show lengthOf, smoothLine;

/// What's seen while a sticker is being made: light going over the photo while the phone looks
/// for things, then scissors that go around what was found, and the piece coming off.

/// The outlines of what's in [picture], in its own points: the large ones, crumbs aren't worth
/// cutting around.
Future<List<List<Offset>>> outlinesOf(ui.Image picture) async {
  final scale = math.min(1.0, 150 / math.max(picture.width, picture.height));
  final width = math.max(1, (picture.width * scale).round());
  final height = math.max(1, (picture.height * scale).round());
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    picture,
    Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
    Offset.zero & Size(width.toDouble(), height.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final drawn = recorder.endRecording();
  final small = await drawn.toImage(width, height);
  drawn.dispose();
  final dots = await small.toByteData();
  small.dispose();
  if (dots == null) return const [];
  final step = Offset(picture.width / width, picture.height / height);
  return [
    for (final loop in loopsAround(dots, width, height))
      smoothLine(
        [for (final point in loop) Offset(point.dx * step.dx, point.dy * step.dy)],
        step: 2.2 * step.dx,
        rounds: 2,
      ),
  ];
}

/// Loops along the edges of all that isn't see-through in [dots] (RGBA), the longest first,
/// each ending where it begins.
List<List<Offset>> loopsAround(ByteData dots, int width, int height) {
  bool full(int x, int y) =>
      x >= 0 && y >= 0 && x < width && y < height && dots.getUint8((y * width + x) * 4 + 3) > 110;
  // Every side of a full point with nothing beside it, so that the full one is on its right.
  final row = width + 1;
  final from = <int, List<int>>{};
  void side(int x, int y, int toX, int toY) =>
      from.putIfAbsent(y * row + x, () => []).add(toY * row + toX);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (!full(x, y)) continue;
      if (!full(x, y - 1)) side(x, y, x + 1, y);
      if (!full(x + 1, y)) side(x + 1, y, x + 1, y + 1);
      if (!full(x, y + 1)) side(x + 1, y + 1, x, y + 1);
      if (!full(x - 1, y)) side(x, y + 1, x, y);
    }
  }
  final loops = <List<Offset>>[];
  while (from.isNotEmpty) {
    final start = from.keys.first;
    var at = start;
    final loop = <Offset>[];
    do {
      loop.add(Offset((at % row).toDouble(), (at ~/ row).toDouble()));
      final ways = from[at]!;
      final next = ways.removeLast();
      if (ways.isEmpty) from.remove(at);
      at = next;
    } while (at != start);
    loops.add([...loop, loop.first]);
  }
  loops.sort((a, b) => b.length.compareTo(a.length));
  return [
    for (final loop in loops)
      if (loop.length > 12 && loop.length > loops.first.length * 0.15) loop,
  ];
}

/// Dashes along [path], from [begin] to [end] of its length.
Path _dashes(ui.PathMetric path, double end, {double dash = 9, double gap = 6}) {
  final out = Path();
  for (var at = 0.0; at < end; at += dash + gap) {
    out.addPath(path.extractPath(at, math.min(end, at + dash)), Offset.zero);
  }
  return out;
}

/// Light that goes up and down over the photo, and a dashed line running around it.
class LookingPainter extends CustomPainter {
  LookingPainter(this.time) : super(repaint: time);

  /// From 0 to 1, over and over.
  final Animation<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(all)
      ..drawRect(all, Paint()..color = const Color(0x52000000));
    final wave = (1 - math.cos(time.value * 2 * math.pi)) / 2;
    final band = size.height * 0.32;
    final y = size.height * wave;
    // Brightest where it's going, with what it leaves behind it fading.
    final down = time.value < 0.5;
    final light = Rect.fromLTRB(0, down ? y - band : y, size.width, down ? y : y + band);
    canvas
      ..drawRect(
        light,
        Paint()
          ..shader = ui.Gradient.linear(
            down ? light.topCenter : light.bottomCenter,
            down ? light.bottomCenter : light.topCenter,
            const [Color(0x00FFD67A), Color(0x8CFFE3A3)],
          ),
      )
      ..drawRect(
        Rect.fromLTRB(0, y - 1.5, size.width, y + 1.5),
        Paint()..color = const Color(0xF2FFF6DF),
      );
    // Little stars that light up as the light goes by.
    final dice = math.Random(7);
    for (var i = 0; i < 16; i++) {
      final spot = Offset(dice.nextDouble() * size.width, dice.nextDouble() * size.height);
      final near = 1 - (spot.dy - y).abs() / (band * 0.8);
      if (near <= 0) continue;
      final reach = (3 + dice.nextDouble() * 5) * near;
      final star = Path()
        ..moveTo(spot.dx, spot.dy - reach)
        ..quadraticBezierTo(spot.dx, spot.dy, spot.dx + reach, spot.dy)
        ..quadraticBezierTo(spot.dx, spot.dy, spot.dx, spot.dy + reach)
        ..quadraticBezierTo(spot.dx, spot.dy, spot.dx - reach, spot.dy)
        ..quadraticBezierTo(spot.dx, spot.dy, spot.dx, spot.dy - reach);
      canvas.drawPath(star, Paint()..color = Colors.white.withValues(alpha: near));
    }
    final edge = Path()
      ..addRRect(RRect.fromRectAndRadius(all.deflate(9), const Radius.circular(14)));
    final around = edge.computeMetrics().first;
    // The dashes come round without a jump.
    final count = (around.length / 16).round();
    final step = around.length / count;
    final line = Path();
    for (var i = 0; i < count; i++) {
      final at = (i + time.value * 8 % 1) * step;
      line.addPath(around.extractPath(at, math.min(around.length, at + step * 0.6)), Offset.zero);
    }
    canvas
      ..drawPath(
        line,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.5,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(LookingPainter old) => old.time != time;
}

/// Scissors around the thing, and then it comes off the photo with its white edge. It ends
/// where the finished sticker is shown.
class CuttingPainter extends CustomPainter {
  CuttingPainter({
    required this.time,
    required this.photo,
    required this.at,
    required this.loops,
    required this.cut,
    required this.from,
    required this.to,
    this.grip = scissorsGrip,
  }) : super(repaint: time);

  final Animation<double> time;
  final ui.Image photo;

  /// Where the photo is.
  final Rect at;

  /// To cut along, where they are on the photo as it's shown.
  final List<List<Offset>> loops;

  /// The sticker as it will be: over the photo, and in the end.
  final ui.Image cut;
  final Rect from;
  final Rect to;

  /// Of the scissors.
  final Color grip;

  late final Path _shape = () {
    final shape = Path()..fillType = PathFillType.evenOdd;
    for (final loop in loops) {
      shape.addPolygon(loop, true);
    }
    return shape;
  }();
  late final List<ui.PathMetric> _ways = [
    for (final loop in loops) (Path()..addPolygon(loop, true)).computeMetrics().first,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final snip = Curves.easeInOutSine.transform((time.value / 0.68).clamp(0.0, 1.0));
    final lift = Curves.easeInOutCubic.transform(((time.value - 0.7) / 0.3).clamp(0.0, 1.0));
    final left = 1 - lift;
    canvas.drawImageRect(
      photo,
      Offset.zero & Size(photo.width.toDouble(), photo.height.toDouble()),
      at,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, left),
    );
    final around = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(at)
      ..addPath(_shape, Offset.zero);
    canvas.drawPath(
      around,
      Paint()..color = Color.fromRGBO(0, 0, 0, 0.5 * left * math.min(1.0, time.value * 5)),
    );
    if (lift > 0) {
      final place = Rect.lerp(from, to, lift)!;
      final up = math.sin(lift * math.pi);
      canvas
        ..save()
        ..translate(place.center.dx, place.center.dy)
        ..rotate(up * 0.07)
        ..scale(1 + up * 0.05)
        ..drawImageRect(
          cut,
          Offset.zero & Size(cut.width.toDouble(), cut.height.toDouble()),
          Rect.fromCenter(center: Offset.zero, width: place.width, height: place.height),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(0, 0, 0, math.min(1.0, lift * 4)),
        )
        ..restore();
    }
    final seen = 1.0 - math.min(1.0, lift * 14);
    if (seen <= 0) return;
    for (final way in _ways) {
      final line = _dashes(way, way.length * snip);
      for (final (color, wide) in [
        (Color.fromRGBO(0, 0, 0, 0.45 * seen), 5.0),
        (Color.fromRGBO(255, 255, 255, seen), 2.8),
      ]) {
        canvas.drawPath(
          line,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = wide,
        );
      }
    }
    if (snip >= 1 || _ways.isEmpty) return;
    final way = _ways.first;
    final tip = way.getTangentForOffset(way.length * snip);
    if (tip == null) return;
    // They turn with the line as a hand would, not with every little bend of it.
    final behind = way.getTangentForOffset(math.max(0, way.length * snip - 14))!;
    final ahead = way.getTangentForOffset(math.min(way.length, way.length * snip + 14))!;
    final turn = (ahead.position - behind.position).direction;
    canvas
      ..save()
      ..translate(tip.position.dx, tip.position.dy)
      ..rotate(turn)
      ..scale(1.3);
    paintScissors(canvas, 0.2 + 0.24 * math.sin(time.value * 75).abs(), grip);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CuttingPainter old) =>
      !identical(old.cut, cut) || old.at != at || old.to != to || !identical(old.loops, loops);
}

/// How long the scissors take: longer for a longer way, but nobody has to wait.
Duration cuttingTime(List<List<Offset>> loops, double fit) => Duration(
  milliseconds: (loops.isEmpty ? 0 : lengthOf(loops.first) * fit * 1.6).clamp(1500, 2600).round(),
);

/// What the scissors are held by, in the app's own colours.
const scissorsGrip = Color(0xFFFFBB2C);

/// Scissors that point to the right and cut where the canvas is, their blades [open] apart.
void paintScissors(Canvas canvas, double open, [Color grip = scissorsGrip]) {
  const steel = Color(0xFFF4F1EC);
  const dark = Color(0x99000000);
  for (final (extra, blade, handle) in [(2.6, dark, dark), (0.0, steel, grip)]) {
    for (final side in const [1.0, -1.0]) {
      canvas
        ..save()
        ..translate(-7, 0)
        ..rotate(open * side)
        ..drawPath(
          Path()
            ..moveTo(-3, -1.8 * side)
            ..lineTo(17, -0.2 * side)
            ..lineTo(-3, 1.8 * side)
            ..close(),
          Paint()
            ..color = blade
            ..style = extra > 0 ? PaintingStyle.stroke : PaintingStyle.fill
            ..strokeWidth = extra,
        )
        ..drawLine(
          const Offset(-2, 0),
          Offset(-9, -3.0 * side),
          Paint()
            ..color = handle
            ..strokeWidth = 3 + extra,
        )
        ..drawOval(
          Rect.fromCenter(center: Offset(-14, -5.0 * side), width: 12, height: 8),
          Paint()
            ..color = handle
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 + extra,
        )
        ..restore();
    }
  }
}
