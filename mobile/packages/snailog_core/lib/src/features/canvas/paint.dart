import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:perfect_freehand/perfect_freehand.dart';

import '../../ui/packs/motif.dart';
import 'rolls.dart';
import 'things.dart';

/// The pictures of the sticker book, by name. Null while one is still being read.
typedef Pictures = ui.Image? Function(String picture);

/// Each thing is drawn once and kept, for as long as it's there: a moved one is another.
final _drawn = Expando<ui.Picture>();

/// Forget how things look: a picture they needed has arrived.
int drawnAgain = 0;
final _drawnAt = Expando<int>();

void paintThing(Canvas canvas, Thing thing, Pictures pictures) {
  var picture = _drawn[thing];
  if (picture == null || (thing is Sticker && _drawnAt[thing] != drawnAgain)) {
    final recorder = ui.PictureRecorder();
    _paint(Canvas(recorder), thing, pictures);
    picture = recorder.endRecording();
    _drawn[thing] = picture;
    _drawnAt[thing] = drawnAgain;
  }
  canvas.drawPicture(picture);
}

void _paint(Canvas canvas, Thing thing, Pictures pictures) {
  if (thing case final Tape tape) {
    _paintTape(canvas, tape);
    return;
  }
  final boxed = thing as Boxed;
  canvas
    ..save()
    ..translate(boxed.pose.at.dx, boxed.pose.at.dy)
    ..rotate(boxed.pose.turn)
    ..scale(boxed.pose.scale);
  final box = Rect.fromCenter(
    center: Offset.zero,
    width: boxed.size.width,
    height: boxed.size.height,
  );
  switch (boxed) {
    case Sticker():
      if (pictures(boxed.picture) case final picture?) {
        final whole = Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble());
        canvas
          ..drawImageRect(
            picture,
            whole,
            box.shift(const Offset(0.2, 0.7)),
            Paint()
              ..filterQuality = FilterQuality.medium
              ..colorFilter = const ColorFilter.mode(Color(0x40321E0A), BlendMode.srcIn)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.6),
          )
          ..drawImageRect(picture, whole, box, Paint()..filterQuality = FilterQuality.medium);
      }
    case Ink():
      for (final stroke in boxed.strokes) {
        paintStroke(canvas, stroke);
      }
    case Frame():
      final outline = frameOutline(boxed.form, box, boxed.corner);
      if (boxed.filled case final filled?) canvas.drawPath(outline, Paint()..color = filled);
      if (boxed.line case final line?) {
        canvas.drawPath(
          outline,
          Paint()
            ..color = line
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 0.6 / boxed.pose.scale,
        );
      }
    case Words():
      setWords(boxed.text, boxed.style)
        ..layout(minWidth: boxed.size.width * _pt, maxWidth: boxed.size.width * _pt)
        ..paintIn(canvas, box.topLeft);
  }
  canvas.restore();
}

// ---- washi

math.Random _dice(int seed) => math.Random(seed);

/// The outline of a strip: its sides beside the line, its ends torn (the last one straight
/// while it's still on the roll).
Path tapeOutline(Tape tape, {bool onRoll = false}) {
  final line = tape.line;
  final half = tape.width / 2;
  final dice = _dice(tape.seed);
  final (left, right) = (<Offset>[], <Offset>[]);
  for (var i = 0; i < line.length; i++) {
    final angle = directionAt(line, i);
    final side = Offset(-math.sin(angle), math.cos(angle)) * half;
    left.add(line[i] - side);
    right.add(line[i] + side);
  }
  List<Offset> torn(Offset a, Offset b, double angle) {
    final count = math.max(4, (tape.width / 1.7).round());
    final out = Offset(math.cos(angle), math.sin(angle));
    return [
      for (var i = 1; i < count; i++)
        Offset.lerp(a, b, i / count)! + out * ((i.isOdd ? 1.1 : -0.2) * (0.45 + dice.nextDouble())),
    ];
  }

  return Path()..addPolygon([
    ...left,
    if (!onRoll) ...torn(left.last, right.last, directionAt(line, line.length - 1)),
    ...right.reversed,
    ...torn(right.first, left.first, directionAt(line, 0) + math.pi),
  ], true);
}

void _paintTape(Canvas canvas, Tape tape, {bool onRoll = false}) {
  if (tape.length < 0.5) return;
  final look = tapeOf(tape.roll);
  final outline = tapeOutline(tape, onRoll: onRoll);
  canvas
    ..drawPath(
      outline.shift(const Offset(0, 0.45)),
      Paint()
        ..color = const Color(0x38321E0A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.7),
    )
    ..save()
    ..clipPath(outline)
    ..drawPath(outline, Paint()..color = look.color.withValues(alpha: 0.93));
  final rows = tape.width > 20 ? 2 : 1;
  final box = tape.width / rows * 0.86;
  final line = tape.line;
  var (at, done) = (1, 0.0);
  final length = tape.length;
  for (var goal = box / 2; goal < length + box / 2; goal += box) {
    while (at < line.length - 1 && done + (line[at] - line[at - 1]).distance < goal) {
      done += (line[at] - line[at - 1]).distance;
      at++;
    }
    final way = line[at] - line[at - 1];
    final part = way.distance;
    // The one across the end is only partly there: it lies further along the same way.
    final spot = part == 0 ? line[at] : line[at - 1] + way * ((goal - done) / part);
    final angle = line.length == 2 ? way.direction : directionAt(line, at);
    canvas
      ..save()
      ..translate(spot.dx, spot.dy)
      ..rotate(angle);
    for (var row = 0; row < rows; row++) {
      canvas
        ..save()
        ..translate(-box / 2, -box * rows / 2 + row * box)
        ..scale(box / Motif.size);
      if (line.length == 2) {
        // Lines that run on into the next box stop at its edge.
        canvas.clipRect(const Rect.fromLTWH(0, -4, Motif.size, Motif.size + 8));
      }
      look.motif.paint(canvas, look.ink);
      canvas.restore();
    }
    canvas.restore();
  }
  canvas.restore();
}

/// A strip that's still being pulled, and the roll it comes from.
void paintPulled(Canvas canvas, Tape tape) {
  _paintTape(canvas, tape, onRoll: true);
  final look = tapeOf(tape.roll);
  final end = tape.line.last;
  final size = tape.width * 0.36 + 2;
  final roll = Rect.fromCenter(center: Offset(size * 0.4, 0), width: size, height: tape.width + 1);
  canvas
    ..save()
    ..translate(end.dx, end.dy)
    ..rotate(directionAt(tape.line, tape.line.length - 1))
    ..drawRRect(
      RRect.fromRectAndRadius(roll.shift(const Offset(0.8, 1)), const Radius.circular(1.2)),
      Paint()
        ..color = const Color(0x50321E0A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4),
    )
    ..drawRRect(
      RRect.fromRectAndRadius(roll, const Radius.circular(1.2)),
      Paint()
        ..shader = ui.Gradient.linear(
          roll.centerLeft,
          roll.centerRight,
          [
            Color.alphaBlend(const Color(0x33000000), look.color),
            Color.alphaBlend(const Color(0x66FFFFFF), look.color),
            Color.alphaBlend(const Color(0x4D000000), look.color),
          ],
          const [0, 0.4, 1],
        ),
    )
    ..restore();
}

// ---- pens

void paintStroke(Canvas canvas, Stroke stroke, {bool live = false}) {
  final paint = Paint()..color = stroke.color;
  switch (stroke.nib) {
    case Nib.rule:
      canvas.drawPath(
        _through(stroke.points),
        paint
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = stroke.width,
      );
    case Nib.marker:
      canvas.drawPath(
        _through(stroke.points),
        paint
          ..color = stroke.color.withValues(alpha: 0.42)
          ..blendMode = BlendMode.multiply
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.square
          ..strokeWidth = stroke.width,
      );
    case Nib.paint:
      _paintBrushed(canvas, stroke);
    case Nib.fountain:
      canvas.drawPath(_broadNib(stroke), paint);
    case Nib.dashes:
      final (long, gap) = (stroke.width * 2.6, stroke.width * 2.4);
      final line = _round(stroke.width, stroke.color);
      for (final metric in _through(stroke.points).computeMetrics()) {
        for (var at = 0.0; at < metric.length; at += long + gap) {
          canvas.drawPath(metric.extractPath(at, at + long), line);
        }
      }
    case Nib.crayon:
      _paintCrayon(canvas, stroke);
    case Nib.neon:
      final path = _through(stroke.points);
      final width = stroke.width;
      canvas
        ..drawPath(path, _round(width * 2.6, stroke.color.withValues(alpha: 0.5), blur: width))
        ..drawPath(path, _round(width * 1.25, stroke.color))
        ..drawPath(path, _round(width * 0.55, _toned(stroke.color, 0.88)));
    case Nib.soft:
      canvas.drawPath(
        _through(stroke.points),
        _round(
          stroke.width * 0.62,
          stroke.color.withValues(alpha: 0.72),
          blur: stroke.width * 0.17,
        ),
      );
    case Nib.glossy:
      _paintGlossy(canvas, stroke);
    case Nib.pencil || Nib.pen || Nib.brush:
      final shape = Path()..addPolygon(_freehand(stroke, live: live), true);
      if (stroke.nib == Nib.pencil) {
        _paintPencil(canvas, shape, stroke);
      } else {
        canvas.drawPath(shape, paint);
      }
  }
}

Paint _round(double width, Color color, {double blur = 0}) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..strokeWidth = width
  ..maskFilter = blur > 0 ? MaskFilter.blur(BlurStyle.normal, blur) : null;

/// A flat nib held at a slant: thin one way, thick the other.
Path _broadNib(Stroke stroke) {
  final line = stroke.points.length < 2 ? stroke.points : smoothLine(stroke.points);
  final nib = Offset.fromDirection(-math.pi / 4, stroke.width / 2);
  final thin = Offset.fromDirection(math.pi / 4, stroke.width * 0.09);
  // The hull of the nib here and one step on. Every piece turns the same way, so that
  // where they lie over each other there's no hole.
  final path = Path();
  final corners = [nib + thin, nib - thin, -nib - thin, -nib + thin];
  if (line.length < 2) {
    return path..addPolygon([for (final corner in corners) line.first + corner], true);
  }
  void piece(List<Offset> all) {
    var area = 0.0;
    for (var i = 0; i < all.length; i++) {
      final (a, b) = (all[i], all[(i + 1) % all.length]);
      area += a.dx * b.dy - b.dx * a.dy;
    }
    path.addPolygon(area < 0 ? all.reversed.toList() : all, true);
  }

  for (var i = 1; i < line.length; i++) {
    final (from, to) = (line[i - 1], line[i]);
    for (var side = 0; side < 4; side++) {
      final (a, b) = (corners[side], corners[(side + 1) % 4]);
      piece([from + a, from + b, to + b, to + a]);
    }
  }
  for (final end in [line.first, line.last]) {
    piece([for (final corner in corners) end + corner]);
  }
  return path;
}

/// Wax on rough paper: most at the heart of the line, crumbling at its sides.
void _paintCrayon(Canvas canvas, Stroke stroke) {
  final width = stroke.width;
  final path = _through(stroke.points);
  final dice = _dice(stroke.seed);
  final (bare, crumbs) = (<Offset>[], <Offset>[]);
  for (final metric in path.computeMetrics()) {
    for (var at = 0.0; at < metric.length; at += 0.35) {
      final spot = metric.getTangentForOffset(at);
      if (spot == null) continue;
      final side = Offset(-spot.vector.dy, spot.vector.dx) * width;
      for (var i = 0; i < 4; i++) {
        final off = dice.nextDouble() - 0.5;
        // Fewer in the middle.
        if (off.abs() * 2 > dice.nextDouble() * 0.8) bare.add(spot.position + side * off);
      }
      crumbs.add(
        spot.position + side * ((dice.nextBool() ? 1 : -1) * (0.44 + dice.nextDouble() * 0.13)),
      );
    }
  }
  canvas
    ..saveLayer(path.getBounds().inflate(width), Paint())
    ..drawPath(path, _round(width * 0.92, stroke.color.withValues(alpha: 0.92)))
    ..drawPoints(
      ui.PointMode.points,
      bare,
      Paint()
        ..blendMode = BlendMode.dstOut
        ..color = const Color(0xB3000000)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 0.32,
    )
    ..drawPoints(
      ui.PointMode.points,
      crumbs,
      Paint()
        ..color = stroke.color
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 0.34,
    )
    ..restore();
}

/// A round, shining string, like icing: darker below, the light coming from the upper left.
void _paintGlossy(Canvas canvas, Stroke stroke) {
  final width = stroke.width;
  final path = _through(stroke.points);
  final up = Offset(-width, -width);
  canvas
    ..drawPath(path.shift(up * -0.1), _round(width, const Color(0x40000000), blur: width * 0.12))
    ..drawPath(path, _round(width, _toned(stroke.color, -0.3)))
    ..drawPath(path.shift(up * 0.05), _round(width * 0.82, _toned(stroke.color, -0.1)))
    ..drawPath(path.shift(up * 0.09), _round(width * 0.62, stroke.color))
    ..drawPath(
      path.shift(up * 0.14),
      _round(width * 0.36, _toned(stroke.color, 0.4), blur: width * 0.05),
    )
    ..drawPath(
      path.shift(up * 0.18),
      _round(width * 0.12, const Color(0xE6FFFFFF), blur: width * 0.02),
    );
}

Path _through(List<Offset> points) {
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  if (points.length == 1) return path..lineTo(points.first.dx + 0.01, points.first.dy);
  for (var i = 1; i < points.length - 1; i++) {
    final middle = (points[i] + points[i + 1]) / 2;
    path.quadraticBezierTo(points[i].dx, points[i].dy, middle.dx, middle.dy);
  }
  return path..lineTo(points.last.dx, points.last.dy);
}

// It measures in dots of a screen: drawn ten times as large, then back.
const _fine = 10.0;

List<Offset> _freehand(Stroke stroke, {required bool live}) {
  final pressures = stroke.pressures;
  final outline = getStroke(
    [
      for (final (index, point) in stroke.points.indexed)
        PointVector(point.dx * _fine, point.dy * _fine, pressures?[index]),
    ],
    options: StrokeOptions(
      size: stroke.width * _fine,
      thinning: switch (stroke.nib) {
        Nib.brush => 0.72,
        Nib.pencil => 0.25,
        _ => 0.35,
      },
      smoothing: 0.6,
      streamline: 0.45,
      simulatePressure: pressures == null,
      isComplete: !live,
      start: stroke.nib == Nib.brush
          ? StrokeEndOptions.start(taperEnabled: true, customTaper: stroke.width * 14)
          : null,
      end: stroke.nib == Nib.brush
          ? StrokeEndOptions.end(taperEnabled: true, customTaper: stroke.width * 22)
          : null,
    ),
  );
  return [for (final point in outline) point / _fine];
}

/// The grain of paper that a pencil skips: light specks over its line.
void _paintPencil(Canvas canvas, Path shape, Stroke stroke) {
  final box = shape.getBounds();
  canvas
    ..saveLayer(box.inflate(0.5), Paint())
    ..drawPath(shape, Paint()..color = stroke.color.withValues(alpha: 0.86));
  final dice = _dice(stroke.seed);
  final specks = <Offset>[];
  for (final point in stroke.points) {
    for (var i = 0; i < 5; i++) {
      specks.add(
        point + Offset(dice.nextDouble() - 0.5, dice.nextDouble() - 0.5) * stroke.width * 1.1,
      );
    }
  }
  canvas
    ..drawPoints(
      ui.PointMode.points,
      specks,
      Paint()
        ..blendMode = BlendMode.dstOut
        ..color = const Color(0x8C000000)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 0.2,
    )
    ..restore();
}

Color _toned(Color color, double by) => by >= 0
    ? Color.lerp(color, const Color(0xFFFFFFFF), by)!
    : Color.lerp(color, const Color(0xFF000000), -by)!;

/// A wide brush, hair by hair, each running dry at its own pace.
void _paintBrushed(Canvas canvas, Stroke stroke) {
  final width = stroke.width;
  final dice = _dice(stroke.seed);
  final line = stroke.points.length < 2
      ? [stroke.points.first, stroke.points.first + Offset(width * 0.5, 0.1)]
      : easedLine(smoothLine(stroke.points), width);
  final sides = [
    for (var i = 0; i < line.length; i++)
      Offset(-math.sin(directionAt(line, i)), math.cos(directionAt(line, i))),
  ];
  final far = [0.0];
  for (var i = 1; i < line.length; i++) {
    far.add(far.last + (line[i] - line[i - 1]).distance);
  }
  final length = far.last;
  final hairs = math.max(10, (width / 0.45).round());
  for (var hair = 0; hair < hairs; hair++) {
    final across = hair / (hairs - 1) * 2 - 1;
    final edge = math.pow(across.abs(), 5).toDouble();
    final off = across * width / 2 * (0.97 + dice.nextDouble() * 0.05);
    final from = -(dice.nextDouble() * 0.14 - edge * 0.1) * width;
    final to = length + (dice.nextDouble() * 0.3 - edge * 0.22 - 0.08) * width;
    final dry = 0.42 + dice.nextDouble() * 0.75 - edge * 0.3;
    final phase = dice.nextDouble() * 50;
    final path = Path();
    var down = false;
    var at = 1;
    for (var s = from; s < to; s += 1) {
      final run = (s - from) / (to - from);
      final gap =
          run > dry &&
          (math.sin(s * 0.9 + phase) + math.sin(s * 0.37 + phase * 2)) * 0.5 >
              0.95 - (run - dry) * 2.1;
      if (gap) {
        down = false;
        continue;
      }
      final inside = s.clamp(0.0, length);
      while (at < line.length - 1 && far[at] < inside) {
        at++;
      }
      final part = far[at] - far[at - 1];
      final t = part == 0 ? 0.0 : (inside - far[at - 1]) / part;
      final side = Offset.lerp(sides[at - 1], sides[at], t)!;
      final beyond = s - inside; // before the start or past the end, straight on
      final spot =
          Offset.lerp(line[at - 1], line[at], t)! +
          side * (off + math.sin(s * 0.13 + phase) * width * 0.006) +
          Offset(side.dy, -side.dx) * beyond;
      down ? path.lineTo(spot.dx, spot.dy) : path.moveTo(spot.dx, spot.dy);
      down = true;
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = _toned(stroke.color, (dice.nextDouble() - 0.45) * 0.2).withValues(alpha: 0.93)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = width / hairs * (1.15 + dice.nextDouble() * 0.75),
    );
  }
}

// ---- frames

Path frameOutline(FrameForm form, Rect box, double corner) {
  final center = box.center;
  Path round(double Function(double angle) reach) {
    const count = 120;
    final points = [
      for (var i = 0; i < count; i++)
        Offset.fromDirection(
          i / count * math.pi * 2 - math.pi / 2,
          reach(i / count * math.pi * 2 - math.pi / 2),
        ),
    ];
    var all = Rect.fromPoints(points.first, points.first);
    for (final point in points) {
      all = all.expandToInclude(Rect.fromPoints(point, point));
    }
    return Path()..addPolygon([
      for (final point in points)
        Offset(
          box.left + (point.dx - all.left) / all.width * box.width,
          box.top + (point.dy - all.top) / all.height * box.height,
        ),
    ], true);
  }

  return switch (form) {
    FrameForm.box => Path()..addRRect(RRect.fromRectAndRadius(box, Radius.circular(corner))),
    FrameForm.circle => Path()..addOval(box),
    FrameForm.star =>
      Path()..addPolygon([
        for (var i = 0; i < 10; i++)
          center +
              Offset(
                math.cos(i * math.pi / 5 - math.pi / 2) * box.width / 2 * (i.isEven ? 1 : 0.5),
                math.sin(i * math.pi / 5 - math.pi / 2) * box.height / 2 * (i.isEven ? 1 : 0.5),
              ),
      ], true),
    FrameForm.heart => () {
      final points = [
        for (var i = 0; i < 72; i++)
          () {
            final t = i / 72 * math.pi * 2;
            return Offset(
              math.pow(math.sin(t), 3).toDouble(),
              -(13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)) /
                  16,
            );
          }(),
      ];
      return Path()..addPolygon([
        for (final point in points)
          Offset(
            center.dx + point.dx * box.width / 2,
            box.top + (point.dy + 0.75) / 1.81 * box.height,
          ),
      ], true);
    }(),
    FrameForm.cloud => round((angle) => 0.8 + 0.2 * math.sin(angle * 3.5).abs()),
  };
}

// ---- words

// Letters are set ten times as large, where hinting and rounding don't show.
const _pt = 10.0;

/// The fonts words can be written in.
const wordFonts = ['Caveat', 'PlusJakartaSans'];

extension type WordSetter(TextPainter painter) {
  void layout({required double minWidth, required double maxWidth}) =>
      painter.layout(minWidth: minWidth, maxWidth: maxWidth);

  void paintIn(Canvas canvas, Offset at) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(1 / _pt);
    painter.paint(canvas, Offset.zero);
    canvas.restore();
  }
}

WordSetter setWords(String text, WordStyle style) => WordSetter(
  TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: style.font,
        package: 'snailog_core',
        fontSize: style.size * _pt,
        height: style.rows,
        letterSpacing: 0,
        color: style.color,
        fontWeight: style.bold ? FontWeight.w800 : FontWeight.w500,
      ),
    ),
    textAlign: style.align,
    textDirection: TextDirection.ltr,
  ),
);

/// How large the box of [text] is: as wide as it, but no wider than [room], or [width].
Size wordsSize(String text, WordStyle style, {double? width, double room = 130}) {
  final setter = setWords(text.isEmpty ? ' ' : text, style)
    ..layout(minWidth: (width ?? 0) * _pt, maxWidth: (width ?? room) * _pt);
  // A little over, or rounding pushes the last word to the next row.
  return Size(width ?? setter.painter.width / _pt + 0.6, setter.painter.height / _pt);
}

// ---- stickers

/// [draw] in a square, cut out with a white edge around it.
ui.Image cutOut(void Function(Canvas canvas) draw, Size size, {double edge = 14}) {
  ui.Image render(Size size, void Function(Canvas canvas) draw) {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size.width.ceil(), size.height.ceil());
    picture.dispose();
    return image;
  }

  final bare = render(size, draw);
  final full = Size(size.width + edge * 2 + 4, size.height + edge * 2 + 4);
  final at = Offset(edge + 2, edge + 2);
  final cut = render(full, (canvas) {
    final white = Paint()..colorFilter = const ColorFilter.mode(Color(0xFFFFFFFF), BlendMode.srcIn);
    for (var reach = edge; reach > 0; reach -= 5) {
      for (var i = 0; i < 36; i++) {
        canvas.drawImage(bare, at + Offset.fromDirection(i * math.pi / 18, reach), white);
      }
    }
    canvas.drawImage(bare, at, Paint());
  });
  return cut;
}
