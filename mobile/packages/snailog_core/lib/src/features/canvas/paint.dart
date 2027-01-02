import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:perfect_freehand/perfect_freehand.dart';

import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import '../../ui/packs/motif.dart';
import 'fonts.dart';
import 'hand.dart';
import 'photo_cuts.dart';
import 'rolls.dart';
import 'things.dart';
import 'turned_frame.dart' show TurnedFrame, paintTurned;

/// The pictures of the sticker book, by name. Null while one is still being read.
typedef Pictures = ui.Image? Function(String picture);

/// Each thing is drawn once and kept, for as long as it's there: a moved one is another.
final _drawn = Expando<ui.Picture>();

/// Forget how things look: a picture they needed has arrived.
int drawnAgain = 0;

/// When each was drawn, or -1 when one of its pictures wasn't there: then it's drawn anew the
/// next time.
final _drawnAt = Expando<int>();

/// [once]: not kept, as [pictures] are of another size than on the screen.
void paintThing(Canvas canvas, Thing thing, Pictures pictures, {bool once = false}) {
  if (once && _waits(thing)) return _paint(canvas, thing, pictures);
  var picture = _drawn[thing];
  if (picture == null || (_waits(thing) && _drawnAt[thing] != drawnAgain)) {
    var whole = true;
    final recorder = ui.PictureRecorder();
    _paint(Canvas(recorder), thing, (id) {
      final found = pictures(id);
      if (found == null) whole = false;
      return found;
    });
    picture?.dispose();
    picture = recorder.endRecording();
    _drawn[thing] = picture;
    _drawnAt[thing] = whole ? drawnAgain : -1;
  }
  canvas.drawPicture(picture);
}

/// About how much [thing] is to draw for the graphics chip; a plain shape is 1.
int weightOf(Thing thing) => switch (thing) {
  Tape() => _tapeWeight(thing),
  Ink(:final strokes) => strokes.fold(0, (sum, one) => sum + _strokeWeight(one)),
  Words(:final style, :final hand) =>
    (style.opacity < 1 || style.shadow != Shade.none ? 4 : 2) +
        (hand?.strokes.fold(0, (sum, one) => sum! + _strokeWeight(one)) ?? 0),
  Photo(:final holes, :final piece) => 8 + holes.length * 2 + (piece == null ? 0 : 4),
  Sticker() || Frame() => 2,
};

int _strokeWeight(Stroke stroke) => switch (stroke.nib) {
  Nib.paint => math.max(10, (stroke.width / 0.45).round()),
  Nib.stamp || Nib.glossy || Nib.neon => 8,
  Nib.pencil || Nib.crayon || Nib.soft => 5,
  _ => 1,
};

int _tapeWeight(Tape tape) {
  final width = math.max(1.0, tape.width);
  if (washiOf(tape.roll) case final own?) {
    final (:spots, :repeat) = own.laid;
    final rounds = repeat <= 0 ? 0 : (tape.length / (repeat * width)).ceil();
    return 6 + spots.length * rounds;
  }
  final rows = width > 20 ? 2 : 1;
  final boxes = (tape.length / (width / rows * 0.86)).ceil() * rows;
  return 5 + boxes * tapeOf(tape.roll).motif.shapes.length;
}

/// A drawing of very many lines in parts, which look the same one after the other.
final _parts = Expando<List<Ink>>();

/// [things] in goes, none of them too much for the graphics chip of a phone to draw at once:
/// with a very full page in one go it gives up, and the screen freezes.
List<List<Thing>> inGoes(Iterable<Thing> things, {int most = 160}) {
  final goes = <List<Thing>>[[]];
  var sum = 0;
  void add(Thing thing, int weight) {
    if (sum > 0 && sum + weight > most) {
      goes.add([]);
      sum = 0;
    }
    goes.last.add(thing);
    sum += weight;
  }

  for (final thing in things) {
    final weight = weightOf(thing);
    if (thing is! Ink || weight <= most || thing.strokes.length == 1) {
      add(thing, weight);
      continue;
    }
    final parts = _parts[thing] ??= () {
      final parts = <Ink>[];
      var (from, sum) = (0, 0);
      for (final (index, stroke) in thing.strokes.indexed) {
        final weight = _strokeWeight(stroke);
        if (index > from && sum + weight > most) {
          parts.add(thing.keeping(thing.strokes.sublist(from, index)));
          (from, sum) = (index, 0);
        }
        sum += weight;
      }
      return parts..add(thing.keeping(thing.strokes.sublist(from)));
    }();
    for (final part in parts) {
      add(part, weightOf(part));
    }
  }
  return goes;
}

/// [goes] painted one over the other into one picture; [first] comes before all of them.
ui.Image paintedInGoes(
  int width,
  int height,
  List<List<Thing>> goes,
  void Function(Canvas canvas, List<Thing> things) paint, {
  void Function(Canvas canvas)? first,
}) {
  ui.Image? image;
  for (final go in goes) {
    final drawn = _goOn(image, go, paint, first);
    final next = drawn.toImageSync(width, height);
    drawn.dispose();
    image?.dispose();
    image = next;
  }
  return image!;
}

/// The same, waiting for each: for pages that are larger than the screen.
Future<ui.Image> paintedInTime(
  int width,
  int height,
  List<List<Thing>> goes,
  void Function(Canvas canvas, List<Thing> things) paint, {
  void Function(Canvas canvas)? first,
}) async {
  ui.Image? image;
  for (final go in goes) {
    final drawn = _goOn(image, go, paint, first);
    try {
      final next = await drawn.toImage(width, height);
      image?.dispose();
      image = next;
    } on Object {
      image?.dispose();
      rethrow;
    } finally {
      drawn.dispose();
    }
  }
  return image!;
}

ui.Picture _goOn(
  ui.Image? before,
  List<Thing> things,
  void Function(Canvas canvas, List<Thing> things) paint,
  void Function(Canvas canvas)? first,
) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (before == null) {
    canvas.save();
    first?.call(canvas);
    canvas.restore();
  } else {
    canvas.drawImage(before, Offset.zero, Paint());
  }
  paint(canvas, things);
  return recorder.endRecording();
}

/// Whether it can look otherwise later on: when its picture has been read, its font fetched.
bool _waits(Thing thing) => switch (thing) {
  Sticker() || Photo() => true,
  Words(:final hand) => hand == null,
  Tape(:final roll) => washiOf(roll) != null,
  Ink(:final strokes) => strokes.any((one) => one.ownPrint != null),
  _ => false,
};

/// Without its colours, and half of it seen.
const _paleOnes = ColorFilter.matrix([
  0.3, 0.59, 0.11, 0, 20, //
  0.3, 0.59, 0.11, 0, 20, //
  0.3, 0.59, 0.11, 0, 20, //
  0, 0, 0, 0.5, 0, //
]);

/// Lines are the same wherever they're moved to.
final _inks = Expando<ui.Picture>();

void _paint(Canvas canvas, Thing thing, Pictures pictures) {
  if (thing case final Tape tape) {
    paintTape(canvas, tape, pictures);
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
        // One that's grey is behind the others, and an emoji is written rather than stuck on.
        if (!boxed.pale && !boxed.picture.startsWith('emoji/')) {
          canvas
            ..save()
            ..translate(box.left + 0.2, box.top + 0.7)
            ..scale(box.width / whole.width, box.height / whole.height);
          final (:image, :scale, :edge) = _shadows[picture] ??= _shadowOf(picture);
          canvas
            ..scale(1 / scale)
            ..drawImage(image, Offset(-edge, -edge), Paint()..filterQuality = FilterQuality.medium)
            ..restore();
        }
        canvas.drawImageRect(
          picture,
          whole,
          box,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = boxed.pale ? _paleOnes : null,
        );
      }
    case Photo():
      paintPhoto(canvas, boxed, pictures(boxed.picture));
    case Ink():
      // One that waits for its picture can't be kept as it is.
      if (_waits(boxed)) {
        for (final stroke in boxed.strokes) {
          paintStroke(canvas, stroke, pictures: pictures);
        }
        break;
      }
      canvas.drawPicture(
        _inks[boxed.strokes] ??= () {
          final recorder = ui.PictureRecorder();
          final own = Canvas(recorder);
          for (final stroke in boxed.strokes) {
            paintStroke(own, stroke);
          }
          return recorder.endRecording();
        }(),
      );
    case Frame():
      final outline = switch (boxed.outline) {
        final drawn? => loopOf(drawn),
        _ => frameOutline(boxed.form, box, boxed.corner, square: boxed.square),
      };
      if (boxed.filled case final filled?) {
        canvas.drawPath(outline, fillOf(filled, boxed.blend, box));
      }
      if (boxed.line case final line?) {
        canvas.drawPath(
          outline,
          Paint()
            ..color = line
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = boxed.wide / boxed.pose.scale,
        );
      }
    case Words(hand: final hand?):
      _paintHand(canvas, hand, boxed.style, box);
    case Words():
      _paintWords(canvas, boxed.text, boxed.style, box, fits: boxed.id.startsWith('plan.'));
  }
  canvas.restore();
}

/// A whole photo with what's around it, its middle where the canvas is. While [picture] is
/// still being read there's paper in its place.
void paintPhoto(Canvas canvas, Photo photo, ui.Image? picture) {
  if (photo.piece != null) return paintPiece(canvas, photo, picture);
  final box = Rect.fromCenter(
    center: Offset.zero,
    width: photo.size.width,
    height: photo.size.height,
  );
  final inner = photo.inner;
  final look = photo.look;
  // A taped one hangs under its tape.
  final sheet = switch (look) {
    PhotoLook.taped => Rect.fromLTRB(box.left, box.top + 3, box.right, box.bottom),
    PhotoLook.corners => inner,
    _ => box,
  };
  final outline = RRect.fromRectAndRadius(
    sheet,
    Radius.circular(switch (look) {
      PhotoLook.round => inner.shortestSide * 0.1,
      PhotoLook.print || PhotoLook.polaroid || PhotoLook.taped => 0.6,
      _ => 0,
    }),
  );
  // Where something was cut out there's no photo, no paper of it, and it has an edge there.
  final open = openIn(photo);
  final whole = Path()..addRRect(outline);
  final lying = open == null ? whole : combined(PathOperation.difference, whole, open);
  _shadeUnder(canvas, lying);
  if (open != null) {
    canvas
      ..save()
      ..clipPath(combined(PathOperation.difference, Path()..addRect(box.inflate(9)), open));
  }
  canvas.drawRRect(outline, Paint()..color = const Color(0xFFFFFDF8));
  if (picture == null) {
    canvas.drawRect(inner, Paint()..color = const Color(0x1F6B5443));
  } else {
    canvas
      ..save()
      ..clipRRect(look == PhotoLook.round ? outline : RRect.fromRectAndRadius(inner, Radius.zero));
    _pictureIn(canvas, photo, picture);
    canvas.restore();
  }
  _rims(canvas, photo);
  if (look == PhotoLook.corners) {
    final side = math.min(9.0, inner.shortestSide * 0.24);
    const out = 1.2;
    for (final (corner, x, y) in [
      (inner.topLeft, 1.0, 1.0),
      (inner.topRight, -1.0, 1.0),
      (inner.bottomRight, -1.0, -1.0),
      (inner.bottomLeft, 1.0, -1.0),
    ]) {
      final tip = corner - Offset(x, y) * out;
      final pocket = Path()
        ..addPolygon([tip, tip + Offset(x * side, 0), tip + Offset(0, y * side)], true);
      canvas
        ..drawPath(pocket.shift(const Offset(0, 0.4)), Paint()..color = const Color(0x33321E0A))
        ..drawPath(pocket, Paint()..color = const Color(0xFF4A3A2E))
        ..drawLine(
          tip + Offset(x * (side - 1.4), y * 0.7),
          tip + Offset(x * 0.7, y * (side - 1.4)),
          Paint()
            ..color = const Color(0x40FFFFFF)
            ..strokeWidth = 0.3,
        );
    }
  }
  if (look == PhotoLook.taped) {
    final wide = math.min(26.0, box.width * 0.5);
    canvas
      ..save()
      ..translate(0, box.top + 3.6)
      ..rotate(-0.05);
    final strip = Path()
      ..addPolygon([
        Offset(-wide / 2, -3.4),
        Offset(wide / 2, -3.4),
        for (var i = 1; i < 6; i++) Offset(wide / 2 + (i.isOdd ? 0.9 : 0), -3.4 + i * 6.8 / 6),
        Offset(wide / 2, 3.4),
        Offset(-wide / 2, 3.4),
        for (var i = 5; i > 0; i--) Offset(-wide / 2 - (i.isOdd ? 0.9 : 0), -3.4 + i * 6.8 / 6),
      ], true);
    canvas
      ..drawPath(strip.shift(const Offset(0, 0.4)), Paint()..color = const Color(0x1F321E0A))
      ..drawPath(strip, Paint()..color = const Color(0xD9F2D9A0))
      ..restore();
  }
  if (open != null) canvas.restore();
}

/// The soft shadow of paper lying on the page; [edge] is how far it goes on past [shape].
void _shadeUnder(Canvas canvas, Path shape, {double edge = 0}) {
  final low = shape.shift(const Offset(0, 0.6));
  for (final wide in const [0.5, 1.3, 2.3]) {
    canvas.drawPath(
      low,
      Paint()
        ..color = const Color(0x12321E0A)
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = wide + edge * 2,
    );
  }
}

/// What's to be seen of [picture], where [photo] has it.
void _pictureIn(Canvas canvas, Photo photo, ui.Image picture) {
  final (w, h) = (picture.width.toDouble(), picture.height.toDouble());
  final part = photo.part;
  paintTurned(
    canvas,
    picture,
    TurnedFrame(
      Rect.fromLTRB(part.left * w, part.top * h, part.right * w, part.bottom * h),
      photo.tilt,
    ),
    photo.inner,
  );
}

/// What's seen of [photo] now, straight and by itself, as a picture [longest] long at most; what
/// was cut out of it is see-through. Also how many dots of it go in one measure of the page.
({ui.Image image, double scale}) seenOf(Photo photo, ui.Image picture, {double longest = 1100}) {
  final inner = photo.inner;
  final scale = longest / inner.longestSide;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(scale)
    ..translate(-inner.left, -inner.top);
  if (openIn(photo) case final open?) {
    canvas.clipPath(combined(PathOperation.difference, Path()..addRect(inner), open));
  }
  _pictureIn(canvas, photo, picture);
  final drawn = recorder.endRecording();
  final image = drawn.toImageSync(
    math.max(1, (inner.width * scale).round()),
    math.max(1, (inner.height * scale).round()),
  );
  drawn.dispose();
  return (image: image, scale: scale);
}

/// All of [picture], see-through where [photo] was cut out.
ui.Image withHoles(Photo photo, ui.Image picture) {
  final size = Size(picture.width.toDouble(), picture.height.toDouble());
  final whole = Photo(
    id: photo.id,
    picture: photo.picture,
    pose: const Pose(Offset.zero),
    size: size,
    look: PhotoLook.plain,
    holes: photo.holes,
  );
  return seenOf(whole, picture, longest: size.longestSide).image;
}

/// A piece as a sticker: as it looks on the page, but without its shadow.
ui.Image pieceSticker(Photo piece, ui.Image picture, {double longest = 520}) {
  final edge = edgeOf(piece) + 0.2;
  final box = Rect.fromCenter(
    center: Offset.zero,
    width: piece.size.width + edge * 2,
    height: piece.size.height + edge * 2,
  );
  final scale = longest / box.longestSide;
  final recorder = ui.PictureRecorder();
  paintPiece(
    Canvas(recorder)
      ..scale(scale)
      ..translate(-box.left, -box.top),
    piece,
    picture,
    shadow: false,
  );
  final drawn = recorder.endRecording();
  final image = drawn.toImageSync(
    math.max(1, (box.width * scale).round()),
    math.max(1, (box.height * scale).round()),
  );
  drawn.dispose();
  return image;
}

/// What was cut out of a photo, with the edge it got.
void paintPiece(Canvas canvas, Photo photo, ui.Image? picture, {bool shadow = true}) {
  final shape = pieceShape(photo);
  if (shape == null) return;
  final edge = edgeOf(photo);
  final paper = Paint()..color = const Color(0xFFFFFDF8);
  final ragged = photo.edge == PieceEdge.torn ? tornShape(photo) : null;
  if (shadow) {
    _shadeUnder(canvas, ragged ?? shape, edge: photo.edge == PieceEdge.white ? edge : 0);
  }
  canvas.drawPath(ragged ?? shape, paper);
  if (photo.edge == PieceEdge.white) {
    canvas.drawPath(
      shape,
      Paint()
        ..color = paper.color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = edge * 2,
    );
  }
  canvas
    ..save()
    ..clipPath(shape);
  if (picture == null) {
    canvas.drawPath(shape, Paint()..color = const Color(0x1F6B5443));
  } else {
    _pictureIn(canvas, photo, picture);
  }
  _rims(canvas, photo);
  canvas.restore();
}

void _rims(Canvas canvas, Photo photo) {
  for (final (:along, :wide) in whiteRims(photo)) {
    canvas.drawPath(
      along,
      Paint()
        ..color = const Color(0xFFFFFDF8)
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = wide,
    );
  }
}

typedef _Shadow = ({ui.Image image, double scale, double edge});

/// The shadow of a sticker, small and soft, made once for its picture.
Expando<_Shadow> _shadows = Expando();

_Shadow _shadowOf(ui.Image picture) {
  const edge = 6.0;
  final scale = math.min(1.0, 128 / math.max(picture.width, picture.height));
  final (width, height) = (picture.width * scale, picture.height * scale);
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..saveLayer(
      null,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: 1.8, sigmaY: 1.8, tileMode: TileMode.decal),
    )
    ..drawImageRect(
      picture,
      Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
      Rect.fromLTWH(edge, edge, width, height),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = const ColorFilter.mode(Color(0x40321E0A), BlendMode.srcIn),
    )
    ..restore();
  final drawn = recorder.endRecording();
  final image = drawn.toImageSync((width + edge * 2).ceil(), (height + edge * 2).ceil());
  drawn.dispose();
  return (image: image, scale: scale, edge: edge);
}

// ---- washi

math.Random _dice(int seed) => math.Random(seed);

/// The points of an end from one side of the strip to the other, in half widths: how far
/// out of where the strip stops being whole, and how far across (-1 to 1).
List<Offset> _cutOf(TapeEnd end, double width) => switch (end) {
  TapeEnd.torn || TapeEnd.straight => const [],
  TapeEnd.slant => const [Offset(1, -1)],
  TapeEnd.slope => const [Offset(1, 1)],
  TapeEnd.ribbon => const [Offset(0.95, -1), Offset(0, 0), Offset(0.95, 1)],
  TapeEnd.point => const [Offset(1, 0)],
  TapeEnd.round => [
    for (var i = 1; i < 16; i++) Offset(math.sin(math.pi * i / 16), -math.cos(math.pi * i / 16)),
  ],
  TapeEnd.teeth => () {
    final count = math.max(3, (width / 2.6).round());
    // As deep as they're wide, whatever the tape.
    return [
      for (var i = 0; i < count; i++) ...[
        if (i > 0) Offset(0, 2 * i / count - 1),
        Offset(1.7 / count, (2 * i + 1) / count - 1),
      ],
    ];
  }(),
};

/// The outline of a strip: its sides beside the line, its ends torn or cut (the last one
/// straight while it's still on the roll).
Path tapeOutline(Tape tape, {bool onRoll = false}) {
  final half = tape.width / 2;
  final dice = _dice(tape.seed);
  final (first, last) = (tape.ends.$1, onRoll ? TapeEnd.straight : tape.ends.$2);
  // What's cut out of an end comes off its length; of a short piece not more than there is.
  final length = tape.length;
  final (begin, finish) = (_cutOf(first, tape.width), _cutOf(last, tape.width));
  double deep(List<Offset> cut) =>
      math.min(cut.fold(0.0, (most, point) => math.max(most, point.dx)) * half, length * 0.45);
  final (off, end) = (deep(begin), deep(finish));
  var line = tape.line;
  if (end > 0) line = cutLine(line, length - end);
  if (off > 0) {
    line = [
      ...cutLine([...line.reversed], length - end - off).reversed,
    ];
  }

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

  List<Offset> ended(TapeEnd way, List<Offset> cut, double deep, Offset a, Offset b, double angle) {
    if (way == TapeEnd.torn) return torn(a, b, angle);
    if (cut.isEmpty) return const [];
    final most = cut.fold(0.0, (most, point) => math.max(most, point.dx));
    final out = Offset(math.cos(angle), math.sin(angle)) * (deep / most);
    return [for (final point in cut) Offset.lerp(a, b, (point.dy + 1) / 2)! + out * point.dx];
  }

  return Path()..addPolygon([
    ...left,
    ...ended(last, finish, end, left.last, right.last, directionAt(line, line.length - 1)),
    ...right.reversed,
    ...ended(first, begin, off, right.first, left.first, directionAt(line, 0) + math.pi),
  ], true);
}

void paintTape(Canvas canvas, Tape tape, Pictures pictures, {bool onRoll = false}) {
  if (tape.length < 0.5) return;
  final look = tapeOf(tape.roll);
  final outline = tapeOutline(tape, onRoll: onRoll);
  // A soft shadow out of three hard ones: a blur for every strip is slow on a phone.
  final under = outline.shift(const Offset(0, 0.45));
  for (final wide in const [0.5, 1.2, 2.0]) {
    canvas.drawPath(
      under,
      Paint()
        ..color = const Color(0x10321E0A)
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = wide,
    );
  }
  canvas
    ..drawPath(under, Paint()..color = const Color(0x1C321E0A))
    ..save()
    ..clipPath(outline)
    ..drawPath(outline, Paint()..color = look.color.withValues(alpha: 0.93));
  if (washiOf(tape.roll) case final own?) {
    paintPrint(canvas, own, tape);
    _paintOwn(canvas, own, tape, pictures);
    canvas.restore();
    return;
  }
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

final _prints = Expando<(OwnWashi, Map<Color, Path>)>();

/// What's printed on a washi of one's own along [tape], which is what it's cut off by.
void paintPrint(Canvas canvas, OwnWashi own, Tape tape) {
  final print = own.print;
  if (print == null) return;
  // Hundreds of squares: worked out once for a strip, not for every picture on the screen.
  final kept = _prints[tape];
  final paths = kept != null && identical(kept.$1, own) ? kept.$2 : _printOf(own, print, tape);
  _prints[tape] = (own, paths);
  for (final MapEntry(key: color, value: path) in paths.entries) {
    canvas.drawPath(path, Paint()..color = color);
  }
}

Map<Color, Path> _printOf(OwnWashi own, WashiPrint print, Tape tape) {
  final paths = <Color, Path>{};
  final line = tape.line;
  final far = [0.0];
  for (var i = 1; i < line.length; i++) {
    far.add(far.last + (line[i] - line[i - 1]).distance);
  }
  final WashiPrint(:weave, :colors, :rows) = print;
  final cell = tape.width / rows;
  Color of(int index) => colors[index % colors.length];
  // Two and two together, also before the beginning.
  int half(int index) => (index - index % 2) ~/ 2;

  final start = own.shift * rows;
  const beyond = 1;
  // On the outside of a bend, columns are further apart.
  final wider = line.length == 2 ? 0.0 : 0.12;
  final last = (start + far.last / cell).ceil() + beyond;
  var at = 1;
  for (var i = start.floor() - beyond; i < last; i++) {
    // The middle of this column on the strip, and the way the strip goes there.
    final goal = (i + 0.5 - start) * cell;
    while (at < line.length - 1 && far[at] < goal) {
      at++;
    }
    final way = line[at] - line[at - 1];
    final part = way.distance;
    final middle = part == 0 ? line[at] : line[at - 1] + way * ((goal - far[at - 1]) / part);
    final angle = line.length == 2 ? way.direction : directionAt(line, at);
    final (cos, sin) = (math.cos(angle) * cell, math.sin(angle) * cell);
    // From the left of the column and the top of the strip, in cells.
    Offset on(double x, double y) {
      final (dx, dy) = (x - 0.5, y - rows / 2);
      return middle + Offset(dx * cos - dy * sin, dx * sin + dy * cos);
    }

    Path path(Color color) => paths[color] ??= Path();
    // A little over the next one, or a thin line of the tape shows between two.
    void box(Color color, double x, double y, double wide, double high) => path(color).addPolygon([
      on(x, y),
      on(x + wide + 0.02, y),
      on(x + wide + 0.02, y + high + 0.02),
      on(x, y + high + 0.02),
    ], true);

    switch (weave) {
      case Weave.checks:
        for (var j = 0; j < rows; j++) {
          if ((i + j).isOdd) box(of(half(i + j)), 0, j.toDouble(), 1, 1);
        }
      case Weave.gingham:
        for (var j = 0; j < rows; j++) {
          final (down, across) = (of(half(i)), of(half(j)));
          final color = switch ((i.isEven, j.isEven)) {
            (true, true) => Color.lerp(down, across, 0.5)!,
            (true, false) => Color.lerp(own.color, down, 0.5)!,
            (false, true) => Color.lerp(own.color, across, 0.5)!,
            _ => null,
          };
          if (color != null) box(color, 0, j.toDouble(), 1, 1);
        }
      case Weave.grid:
        box(of(i), 0.44, 0, 0.12, rows.toDouble());
        for (var j = 0; j < rows; j++) {
          box(of(j), -wider, j + 0.44, 1 + wider * 2, 0.12);
        }
      case Weave.stripes:
        if (i.isOdd) box(of(half(i)), 0, 0, 1, rows.toDouble());
      case Weave.lines:
        // The tape is seen on both sides of each.
        final high = rows / (rows * 2 + 1);
        for (var j = 0; j < rows; j++) {
          box(of(j), -wider, (j * 2 + 1) * high, 1 + wider * 2, high);
        }
      case Weave.slanted:
        // Square by square, so they bend with the strip: two halves of each, cut from corner to
        // corner, and each a little on along its line.
        final more = 0.04 + wider * 0.7;
        for (var j = 0; j < rows; j++) {
          final odd = (i + j).isOdd;
          path(of(half(i + j + (odd ? 0 : 1)))).addPolygon(
            odd
                ? [
                    on(more, j - more),
                    on(1 + more, j - more),
                    on(-more, j + 1 + more),
                    on(-more, j + more),
                  ]
                : [
                    on(1 + more, j - more),
                    on(1 + more, j + 1 - more),
                    on(1 - more, j + 1 + more),
                    on(-more, j + 1 + more),
                  ],
            true,
          );
        }
      case Weave.dots:
        // Every other column half a row further, also half over the edges.
        for (var j = 0; j < rows + i % 2; j++) {
          path(
            of(half(i) + j),
          ).addOval(Rect.fromCircle(center: on(0.5, j + (i.isEven ? 0.5 : 0)), radius: cell * 0.3));
        }
      case Weave.triangles:
        for (var j = 0; j < rows; j++) {
          path(of(i + j))
              .addPolygon([on(0.5, j + 0.1), on(0.95, j + 0.9), on(0.05, j + 0.9)], true);
        }
    }
  }
  return paths;
}

/// The stickers of a washi of one's own along [tape], which is what it's cut off by.
void _paintOwn(Canvas canvas, OwnWashi own, Tape tape, Pictures pictures) {
  final (:spots, :repeat) = own.laid;
  if (repeat <= 0) return;
  final line = tape.line;
  final far = [0.0];
  for (var i = 1; i < line.length; i++) {
    far.add(far.last + (line[i] - line[i - 1]).distance);
  }
  final (wide, length) = (tape.width, far.last);
  final round = repeat * wide;
  for (final spot in spots) {
    // One can lie across either end, and be seen there for a part.
    final reach = own.byHand ? spot.size * wide * 0.75 : (own.size + own.gap) * wide / 2;
    final first = spot.at.dx * wide;
    var at = 1;
    for (
      var goal = own.byHand && first - round > -reach ? first - round : first;
      goal < length + reach;
      goal += round
    ) {
      while (at < line.length - 1 && far[at] < goal) {
        at++;
      }
      final way = line[at] - line[at - 1];
      final part = way.distance;
      final on = part == 0 ? line[at] : line[at - 1] + way * ((goal - far[at - 1]) / part);
      canvas
        ..save()
        ..translate(on.dx, on.dy)
        ..rotate(line.length == 2 ? way.direction : directionAt(line, at))
        ..translate(0, spot.at.dy * wide);
      paintSpot(canvas, spot, wide, pictures);
      canvas.restore();
    }
  }
}

/// A shape as large as [side], its middle where the canvas is.
void paintShape(Canvas canvas, FrameForm form, Color color, double side) {
  // A box and a circle are as wide as they're high here.
  final size = switch (form.size) {
    Size(width: 40, height: 38) => const Size.square(1),
    final size => size / size.longestSide,
  };
  canvas.drawPath(
    frameOutline(
      form,
      Rect.fromCenter(center: Offset.zero, width: size.width * side, height: size.height * side),
      0,
    ),
    Paint()..color = color,
  );
}

/// One sticker of a washi that's [wide], its middle where the canvas is.
void paintSpot(Canvas canvas, WashiSpot spot, double wide, Pictures pictures) {
  if (shapeOf(spot.picture) case (final form, final color)?) {
    canvas
      ..save()
      ..rotate(spot.turn);
    paintShape(canvas, form, color, spot.size * wide);
    canvas.restore();
    return;
  }
  final picture = pictures(spot.picture);
  if (picture == null) return;
  final (w, h) = (picture.width.toDouble(), picture.height.toDouble());
  final fit = spot.size * wide / math.max(w, h);
  canvas
    ..save()
    ..rotate(spot.turn)
    ..drawImageRect(
      picture,
      Rect.fromLTWH(0, 0, w, h),
      Rect.fromCenter(center: Offset.zero, width: w * fit, height: h * fit),
      Paint()..filterQuality = FilterQuality.medium,
    )
    ..restore();
}

/// A strip that's still being pulled, and the roll it comes from.
void paintPulled(Canvas canvas, Tape tape, Pictures pictures) {
  paintTape(canvas, tape, pictures, onRoll: true);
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

void paintStroke(Canvas canvas, Stroke stroke, {bool live = false, Pictures? pictures}) {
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
      _paintBrushed(canvas, stroke, live: live);
    case Nib.fountain:
      canvas.drawPath(_broadNib(stroke), paint);
    case Nib.dashes:
      final (long, gap) = (stroke.width * 2.6, stroke.width * 2.4);
      final all = Path();
      for (final metric in _through(stroke.points).computeMetrics()) {
        for (var at = 0.0; at < metric.length; at += long + gap) {
          all.addPath(metric.extractPath(at, at + long), Offset.zero);
        }
      }
      canvas.drawPath(all, _round(stroke.width, stroke.color));
    case Nib.sponge:
      _paintSponge(canvas, stroke);
    case Nib.stamp:
      _paintStamp(canvas, stroke, pictures);
    case Nib.crayon:
      _paintCrayon(canvas, stroke, live: live);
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

ui.Image? _spongeLook;

/// The pictures kept can be lost while the app is away.
void forgetLooks() {
  _spongeLook = null;
  _shadows = Expando();
  drawnAgain++;
}

/// What one dab of a sponge leaves, in white: full in the middle, open pores, a ragged edge.
ui.Image _dabLook() {
  const side = 160.0;
  const center = Offset(side / 2, side / 2);
  final dice = _dice(7);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawCircle(
      center,
      side / 2,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          side / 2,
          const [Color(0xFFFFFFFF), Color(0xD9FFFFFF), Color(0x59FFFFFF), Color(0x00FFFFFF)],
          const [0, 0.45, 0.78, 1],
        ),
    );
  Offset spot(double reach) =>
      center +
      Offset.fromDirection(
        dice.nextDouble() * math.pi * 2,
        math.sqrt(dice.nextDouble()) * reach * side / 2,
      );
  // Pores, a few large ones among many small.
  for (final (count, size) in const [(420, 1.6), (150, 3.0), (34, 5.5)]) {
    canvas.drawPoints(
      ui.PointMode.points,
      [for (var i = 0; i < count; i++) spot(1)],
      Paint()
        ..blendMode = BlendMode.dstOut
        ..color = const Color(0x8C000000)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = size,
    );
  }
  // And flecks where its edge just touched.
  canvas.drawPoints(
    ui.PointMode.points,
    [for (var i = 0; i < 170; i++) spot(0.97)],
    Paint()
      ..color = const Color(0x80FFFFFF)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.8,
  );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(side.toInt(), side.toInt());
  picture.dispose();
  return image;
}

/// Dab after dab along the way of the finger, over each other; the ink in it gets less.
void _paintSponge(Canvas canvas, Stroke stroke) {
  final look = _spongeLook ??= _dabLook();
  final side = look.width.toDouble();
  final width = stroke.width;
  final dice = _dice(stroke.seed);
  final (places, colors) = (<RSTransform>[], <Color>[]);
  void dab(Offset at, double far) {
    final size = width * (0.88 + dice.nextDouble() * 0.2);
    final shake = Offset(dice.nextDouble() - 0.5, dice.nextDouble() - 0.5) * width * 0.12;
    places.add(
      RSTransform.fromComponents(
        rotation: dice.nextDouble() * math.pi * 2,
        scale: size / side,
        anchorX: side / 2,
        anchorY: side / 2,
        translateX: at.dx + shake.dx,
        translateY: at.dy + shake.dy,
      ),
    );
    final left = math.max(0.35, 1 - far / 260);
    colors.add(stroke.color.withValues(alpha: 0.5 * left));
  }

  final step = width * 0.3;
  dab(stroke.points.first, 0);
  var (far, next) = (0.0, step);
  for (var i = 1; i < stroke.points.length; i++) {
    final (from, to) = (stroke.points[i - 1], stroke.points[i]);
    final part = (to - from).distance;
    while (part > 0 && far + part >= next) {
      dab(Offset.lerp(from, to, (next - far) / part)!, next);
      next += step;
    }
    far += part;
  }
  canvas.drawAtlas(
    look,
    places,
    List.filled(places.length, Offset.zero & Size(side, side)),
    colors,
    BlendMode.modulate,
    null,
    Paint()..filterQuality = FilterQuality.medium,
  );
}

/// [day] as it's set on a date stamp.
String stampedDay(DateTime day) => switch (appLanguage) {
  AppLanguage.japanese ||
  AppLanguage.korean ||
  AppLanguage.chinese => '${day.year}.${day.month}.${day.day}',
  _ => '${day.day} ${shortMonth(day.month).toUpperCase()} ${day.year}',
};

/// Rubber on paper: one ink, darker where the picture is, and not everywhere the same.
void _paintStamp(Canvas canvas, Stroke stroke, Pictures? pictures) {
  final width = stroke.width;
  final dice = _dice(stroke.seed);
  final box = Rect.fromCenter(center: Offset.zero, width: width, height: width);
  final print = stroke.print ?? allStickers.first;
  final Color(:r, :g, :b) = stroke.color;
  canvas
    ..save()
    ..translate(stroke.points.last.dx, stroke.points.last.dy)
    // Never quite straight.
    ..rotate((dice.nextDouble() - 0.5) * 0.12)
    ..saveLayer(
      box.inflate(1),
      Paint()
        ..color = const Color(0xE6000000)
        // Light parts of the picture take less ink.
        ..colorFilter = ColorFilter.matrix([
          0, 0, 0, 0, r * 255, //
          0, 0, 0, 0, g * 255, //
          0, 0, 0, 0, b * 255, //
          -0.24, -0.47, -0.09, 1, 0, //
        ]),
    );
  final kind = print.split(':');
  if (kind.length == 2) {
    _paintDate(canvas, kind.last, width, round: kind.first == 'round');
  } else if (stroke.ownPrint case final own?) {
    if (pictures?.call(own) case final picture?) {
      final size = Size(picture.width.toDouble(), picture.height.toDouble());
      final fit = width * 0.98 / size.longestSide;
      canvas.drawImageRect(
        picture,
        Offset.zero & size,
        Rect.fromCenter(center: Offset.zero, width: size.width * fit, height: size.height * fit),
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
  } else {
    final (motif, _) = motifStickers[print] ?? motifStickers.values.first;
    canvas
      ..save()
      ..scale(width / Motif.size)
      ..translate(-Motif.size / 2, -Motif.size / 2);
    motif.paint(canvas, const Color(0xFF000000));
    canvas.restore();
  }
  Offset spot() => Offset(dice.nextDouble() - 0.5, dice.nextDouble() - 0.5) * width;
  for (final (count, size, much) in const [(260, 0.012, 0.75), (60, 0.03, 0.45), (5, 0.3, 0.14)]) {
    canvas.drawPoints(
      ui.PointMode.points,
      [for (var i = 0; i < count; i++) spot()],
      Paint()
        ..blendMode = BlendMode.dstOut
        ..color = const Color(0xFF000000).withValues(alpha: much)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width * size,
    );
  }
  canvas
    ..restore()
    ..restore();
}

/// A date in a bar, or across a round one like that of a post office.
void _paintDate(Canvas canvas, String date, double width, {required bool round}) {
  const black = Color(0xFF000000);
  Paint line(double wide) => Paint()
    ..color = black
    ..style = PaintingStyle.stroke
    ..strokeWidth = width * wide;
  final words = TextPainter(
    text: TextSpan(
      text: date,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        package: 'snailog_core',
        fontSize: 40,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
        color: black,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final scale = width * (round ? 0.84 : 0.86) / words.width;
  final high = words.height * scale;
  if (round) {
    canvas
      ..drawCircle(Offset.zero, width * 0.48, line(0.022))
      ..drawCircle(Offset.zero, width * 0.42, line(0.01));
    final bar = Rect.fromCenter(center: Offset.zero, width: width * 0.96, height: high * 1.25);
    // The bar lies over the rings.
    canvas
      ..drawRect(bar, Paint()..blendMode = BlendMode.clear)
      ..drawLine(bar.topLeft, bar.topRight, line(0.018))
      ..drawLine(bar.bottomLeft, bar.bottomRight, line(0.018));
    for (final up in const [-1.0, 1.0]) {
      final star = Offset(0, up * (bar.height / 2 + width * 0.14));
      canvas.drawPath(
        frameOutline(
          FrameForm.star,
          Rect.fromCenter(center: star, width: width * 0.13, height: width * 0.13),
          0,
        ),
        Paint()..color = black,
      );
    }
  } else {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: width * 0.97, height: high * 1.5),
        Radius.circular(width * 0.03),
      ),
      line(0.022),
    );
  }
  canvas
    ..save()
    ..scale(scale);
  words
    ..paint(canvas, Offset(-words.width / 2, -words.height / 2))
    ..dispose();
  canvas.restore();
}

/// Wax on rough paper: most at the heart of the line, crumbling at its sides.
void _paintCrayon(Canvas canvas, Stroke stroke, {required bool live}) {
  final width = stroke.width;
  final path = _through(stroke.points);
  final dice = _dice(stroke.seed);
  final (bare, crumbs) = (<Offset>[], <Offset>[]);
  for (final metric in path.computeMetrics()) {
    for (var at = 0.0; at < metric.length; at += live ? 0.8 : 0.35) {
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

/// How dark a pencil is: a stylus that's pressed leaves more behind, one that's laid down less.
double _leadOf(Stroke stroke) {
  final pressures = stroke.pressures;
  if (pressures == null || pressures.isEmpty) return 0.86;
  final pressed = pressures.reduce((sum, one) => sum + one) / pressures.length;
  return (0.4 + 0.6 * math.pow(pressed.clamp(0, 1), 0.7)) * (1 - 0.45 * stroke.flat);
}

/// The grain of paper that a pencil skips: light specks over its line, many where it's wide.
void _paintPencil(Canvas canvas, Path shape, Stroke stroke) {
  final box = shape.getBounds();
  canvas
    ..saveLayer(box.inflate(0.5), Paint())
    ..drawPath(shape, Paint()..color = stroke.color.withValues(alpha: _leadOf(stroke)));
  final dice = _dice(stroke.seed);
  final specks = <Offset>[];
  final many = math.max(5, math.min(5 + (stroke.flat * 36).round(), 12000 ~/ stroke.points.length));
  for (final point in stroke.points) {
    for (var i = 0; i < many; i++) {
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
void _paintBrushed(Canvas canvas, Stroke stroke, {required bool live}) {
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
  // While it's drawn there are fewer and wider hairs, to keep up with the finger.
  final hairs = math.max(10, (width / (live ? 0.9 : 0.45)).round());
  final step = live ? 2.0 : 1.0;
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
    for (var s = from; s < to; s += step) {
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

/// Around [loop]: bending through its points, or straight between them if it's only corners.
Path loopOf(List<Offset> loop) {
  if (loop.length < 20) return Path()..addPolygon(loop, true);
  final start = (loop.last + loop.first) / 2;
  final path = Path()..moveTo(start.dx, start.dy);
  for (var i = 0; i < loop.length; i++) {
    final middle = (loop[i] + loop[(i + 1) % loop.length]) / 2;
    path.quadraticBezierTo(loop[i].dx, loop[i].dy, middle.dx, middle.dy);
  }
  return path..close();
}

/// [color] over [box], or from it to another.
Paint fillOf(Color color, Blend? blend, Rect box) {
  final paint = Paint()..color = color;
  if (blend == null) return paint;
  final colors = [color, blend.to];
  return paint
    ..color = const Color(0xFF000000)
    ..shader = switch (blend.lean) {
      Lean.down => ui.Gradient.linear(box.topCenter, box.bottomCenter, colors),
      Lean.across => ui.Gradient.linear(box.centerLeft, box.centerRight, colors),
      Lean.slant => ui.Gradient.linear(box.topLeft, box.bottomRight, colors),
      Lean.round => ui.Gradient.radial(box.center, box.longestSide * 0.55, colors),
    };
}

Path _polygon(Rect box, List<(double, double)> points) => Path()
  ..addPolygon([
    for (final (x, y) in points) Offset(box.left + x * box.width, box.top + y * box.height),
  ], true);

/// A point of a bow from the upper to the lower tip of the moon, [deep] to the left.
(double, double) _bow(double t, double tip, double deep) {
  final angle = -math.pi / 2 - t * math.pi;
  return (tip + 0.38 + math.cos(angle) * (deep + 0.38), 0.5 + math.sin(angle) * 0.5);
}

/// [square] are the corners of a box that aren't rounded, as in [Frame.square].
Path frameOutline(FrameForm form, Rect box, double corner, {int square = 0}) {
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
    FrameForm.box => () {
      Radius at(int index) => square & (1 << index) != 0
          ? Radius.zero
          : Radius.circular(math.min(corner, box.shortestSide / 2));
      return Path()..addRRect(
        RRect.fromRectAndCorners(
          box,
          topLeft: at(0),
          topRight: at(1),
          bottomRight: at(2),
          bottomLeft: at(3),
        ),
      );
    }(),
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
    FrameForm.flower => round((angle) => 0.62 + 0.38 * math.cos((angle + math.pi / 2) * 2.5).abs()),
    FrameForm.burst => _polygon(box, [
      for (var i = 0; i < 28; i++)
        (
          0.5 + math.cos(i * math.pi / 14) * (i.isEven ? 0.5 : 0.4),
          0.5 + math.sin(i * math.pi / 14) * (i.isEven ? 0.5 : 0.4),
        ),
    ]),
    FrameForm.triangle => _polygon(box, const [(0.5, 0), (1, 1), (0, 1)]),
    FrameForm.diamond => _polygon(box, const [(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)]),
    FrameForm.hexagon => _polygon(box, const [
      (0.25, 0),
      (0.75, 0),
      (1, 0.5),
      (0.75, 1),
      (0.25, 1),
      (0, 0.5),
    ]),
    FrameForm.arrow => _polygon(box, const [
      (0, 0.3),
      (0.6, 0.3),
      (0.6, 0),
      (1, 0.5),
      (0.6, 1),
      (0.6, 0.7),
      (0, 0.7),
    ]),
    FrameForm.banner => _polygon(box, const [
      (0, 0),
      (1, 0),
      (0.88, 0.5),
      (1, 1),
      (0, 1),
      (0.12, 0.5),
    ]),
    FrameForm.tag => Path.combine(
      PathOperation.difference,
      _polygon(box, const [(0.24, 0), (1, 0), (1, 1), (0.24, 1), (0, 0.68), (0, 0.32)]),
      Path()..addOval(
        Rect.fromCircle(
          center: Offset(box.left + box.width * 0.17, center.dy),
          radius: box.shortestSide * 0.1,
        ),
      ),
    ),
    FrameForm.ticket => Path.combine(
      PathOperation.difference,
      Path()..addRRect(RRect.fromRectAndRadius(box, Radius.circular(corner))),
      Path()
        ..addOval(Rect.fromCircle(center: box.centerLeft, radius: box.shortestSide * 0.2))
        ..addOval(Rect.fromCircle(center: box.centerRight, radius: box.shortestSide * 0.2)),
    ),
    FrameForm.stamp => () {
      final (across, down) = (9, (9 * box.height / box.width).round());
      final (w, h) = (box.width / across, box.height / down);
      final holes = Path();
      for (var i = 0; i <= across; i++) {
        for (final y in [box.top, box.bottom]) {
          holes.addOval(
            Rect.fromCenter(center: Offset(box.left + i * w, y), width: w * 0.6, height: w * 0.6),
          );
        }
      }
      for (var i = 1; i < down; i++) {
        for (final x in [box.left, box.right]) {
          holes.addOval(
            Rect.fromCenter(center: Offset(x, box.top + i * h), width: w * 0.6, height: w * 0.6),
          );
        }
      }
      return Path.combine(PathOperation.difference, Path()..addRect(box), holes);
    }(),
    FrameForm.bubble =>
      Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(box.left, box.top, box.width, box.height * 0.8),
            Radius.circular(box.shortestSide * 0.26),
          ),
        )
        ..addPath(_polygon(box, const [(0.22, 0.78), (0.44, 0.78), (0.2, 1)]), Offset.zero),
    FrameForm.moon => _polygon(box, [
      // Round the outside, and back along the inside.
      for (var i = 0; i <= 30; i++) _bow(i / 30, 0.62, 0.62),
      for (var i = 30; i >= 0; i--) _bow(i / 30, 0.62, 0.2),
    ]),
    FrameForm.drop => () {
      Offset at(double x, double y) => Offset(box.left + x * box.width, box.top + y * box.height);
      final (a, b, c, d) = (at(0.5, 0), at(1, 0.42), at(1, 0.66), at(0.5, 1));
      final (e, f, g, h) = (at(1, 0.86), at(0, 0.86), at(0, 0.66), at(0, 0.42));
      return Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(b.dx, b.dy, c.dx, c.dy)
        ..quadraticBezierTo(e.dx, box.bottom, d.dx, d.dy)
        ..quadraticBezierTo(f.dx, box.bottom, g.dx, g.dy)
        ..quadraticBezierTo(h.dx, h.dy, a.dx, a.dy)
        ..close();
    }(),
    FrameForm.leaf =>
      Path()
        ..moveTo(box.left, center.dy)
        ..quadraticBezierTo(
          box.left + box.width * 0.45,
          box.top - box.height * 0.5,
          box.right,
          center.dy,
        )
        ..quadraticBezierTo(
          box.left + box.width * 0.45,
          box.bottom + box.height * 0.5,
          box.left,
          center.dy,
        )
        ..close(),
  };
}

// ---- words

// Letters are set ten times as large, where hinting and rounding don't show.
const _pt = 10.0;

TextPainter _setWords(String text, WordStyle style, {bool edge = false, bool shaded = false}) {
  final letters = style.size * _pt;
  final shades = !shaded
      ? null
      : switch (style.shadow) {
          Shade.none => null,
          Shade.soft => [
            Shadow(
              color: style.shadowColor.withValues(alpha: 0.6),
              offset: Offset(letters * 0.04, letters * 0.07),
              blurRadius: letters * 0.13,
            ),
          ],
          Shade.hard => [
            Shadow(color: style.shadowColor, offset: Offset(letters * 0.07, letters * 0.07)),
          ],
          Shade.glow => [
            Shadow(color: style.shadowColor, blurRadius: letters * 0.18),
            Shadow(color: style.shadowColor, blurRadius: letters * 0.45),
          ],
        };
  final around = Paint()
    ..color = style.edgeColor
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    // Half of it is hidden behind the letters.
    ..strokeWidth = letters * style.edge * 2;
  final look = fontStyle(style.font, bold: style.bold);
  return TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: look.fontFamily,
        fontFamilyFallback: look.fontFamilyFallback,
        fontWeight: look.fontWeight,
        fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
        fontSize: letters,
        height: style.rows,
        letterSpacing: style.spacing * letters,
        color: edge ? null : style.color,
        foreground: edge ? around : null,
        shadows: shades,
        decoration: TextDecoration.combine([
          if (style.underline) TextDecoration.underline,
          if (style.strike) TextDecoration.lineThrough,
        ]),
        decorationColor: edge ? style.edgeColor : style.color,
      ),
    ),
    textAlign: style.align,
    textDirection: TextDirection.ltr,
  );
}

/// [text] in [box]: what it lies on, its shadow, the line around it, and the letters. With [fits]
/// the box was made for it without knowing quite how wide those are: with a row too many they're
/// a little smaller.
void _paintWords(Canvas canvas, String text, WordStyle own, Rect box, {bool fits = false}) {
  var style = own;
  if (fits) {
    for (var times = 0; times < 8; times++) {
      final set = _setWords(text, style)
        ..layout(minWidth: box.width * _pt, maxWidth: box.width * _pt);
      final high = set.height;
      set.dispose();
      if (high < (box.height + style.size * style.rows / 2) * _pt) break;
      style = style.copyWith(size: style.size * 0.965);
    }
  }
  TextPainter set({bool edge = false, bool shaded = false}) =>
      _setWords(text, style, edge: edge, shaded: shaded)
        ..layout(minWidth: box.width * _pt, maxWidth: box.width * _pt);
  final letters = style.size * _pt;
  final whole = (Offset.zero & (box.size * _pt)).inflate(letters * 1.2);
  canvas
    ..save()
    ..translate(box.left, box.top)
    ..scale(1 / _pt);
  if (style.opacity < 1) {
    canvas.saveLayer(
      whole,
      Paint()..color = const Color(0xFF000000).withValues(alpha: style.opacity),
    );
  }
  final edged = style.edge > 0;
  final top = set(shaded: !edged);
  final backing = Paint()..color = style.backColor;
  switch (style.back) {
    case Backing.none:
      break;
    case Backing.label:
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            -letters * 0.35,
            -letters * 0.12,
            box.width * _pt + letters * 0.35,
            box.height * _pt + letters * 0.12,
          ),
          Radius.circular(letters * 0.3),
        ),
        backing,
      );
    case Backing.marker:
      for (final row in top.computeLineMetrics()) {
        if (row.width < 1) continue;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              row.left - letters * 0.14,
              row.baseline - letters * 0.5,
              row.left + row.width + letters * 0.14,
              row.baseline + letters * 0.18,
            ),
            Radius.circular(letters * 0.08),
          ),
          backing,
        );
      }
  }
  if (edged) set(edge: true, shaded: true).paint(canvas, Offset.zero);
  top.paint(canvas, Offset.zero);
  if (style.opacity < 1) canvas.restore();
  canvas.restore();
}

/// One line of handwriting, in [color] when it has none of its own or [solid].
void paintHandStroke(
  Canvas canvas,
  Stroke stroke,
  Color color, {
  bool solid = false,
  double wider = 1,
  double more = 0,
}) {
  final full = Hand.full(stroke);
  final marks = stroke.nib == Nib.marker;
  paintStroke(
    canvas,
    Stroke(
      nib: full.nib,
      color: stroke.color == Hand.ink || solid && !marks ? color : stroke.color,
      size: marks ? full.size : full.size * wider + more * 2 / full.nib.size,
      points: full.points,
      pressures: full.pressures,
    ),
  );
}

/// What [hand] has in [box], with all that words in [style] can have.
void _paintHand(Canvas canvas, Hand hand, WordStyle style, Rect box) {
  final letters = style.size;
  final whole = box.inflate(letters * 1.4);
  if (style.opacity < 1) {
    canvas.saveLayer(
      whole,
      Paint()..color = const Color(0xFF000000).withValues(alpha: style.opacity),
    );
  }
  final backing = Paint()..color = style.backColor;
  if (style.back == Backing.label) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          box.left - letters * 0.35,
          box.top - letters * 0.12,
          box.right + letters * 0.35,
          box.bottom + letters * 0.12,
        ),
        Radius.circular(letters * 0.3),
      ),
      backing,
    );
  }
  for (final (index, row) in hand.rows.indexed) {
    if (row.isEmpty) continue;
    final wide = hand.widths[index];
    final (:at, :scale) = handRow(style, box.size, index, wide: wide);
    canvas
      ..save()
      ..translate(box.center.dx + at.dx, box.center.dy + at.dy)
      ..scale(scale);
    final from = row.fold(wide, (least, one) => math.min(least, one.bounds.left));
    if (style.back == Backing.marker) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(from - 1, Hand.foot - 4.6, wide + 1, Hand.foot + 1.4),
          const Radius.circular(0.7),
        ),
        backing,
      );
    }
    if (style.italic) {
      canvas
        ..translate(0.2 * Hand.foot, 0)
        ..skew(-0.2, 0);
    }
    final wider = style.bold ? 1.5 : 1.0;
    void all({Color? color, double more = 0}) {
      // What's marked lies under what's written.
      for (final marks in color == null ? const [true, false] : const [false]) {
        for (final one in row) {
          if ((one.nib == Nib.marker) != marks) continue;
          paintHandStroke(
            canvas,
            one,
            color ?? style.color,
            solid: color != null || style.solid,
            wider: wider,
            more: more,
          );
        }
      }
    }

    void shade(Offset by, Color color, double blur, double more) {
      canvas
        ..save()
        ..translate(by.dx, by.dy);
      if (blur > 0) {
        canvas.saveLayer(
          Rect.fromLTRB(-3, -3, wide + 3, Hand.high + 3),
          Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        );
      }
      all(color: color, more: more);
      if (blur > 0) canvas.restore();
      canvas.restore();
    }

    final edge = style.edge * 6;
    switch (style.shadow) {
      case Shade.none:
        break;
      case Shade.soft:
        shade(const Offset(0.25, 0.45), style.shadowColor.withValues(alpha: 0.6), 0.35, edge);
      case Shade.hard:
        shade(const Offset(0.45, 0.45), style.shadowColor, 0, edge);
      case Shade.glow:
        shade(Offset.zero, style.shadowColor, 0.7, edge + 0.2);
    }
    if (edge > 0) all(color: style.edgeColor, more: edge);
    all();
    for (final (on, y) in [(style.underline, Hand.foot + 1.5), (style.strike, Hand.foot - 2.3)]) {
      if (!on) continue;
      paintHandStroke(
        canvas,
        Stroke(
          nib: Nib.pen,
          color: style.color,
          size: 0.8,
          points: [
            Offset(from - 0.8, y + 0.3),
            Offset((from + wide) / 2, y - 0.3),
            Offset(wide + 0.8, y),
          ],
        ),
        style.color,
      );
    }
    canvas.restore();
  }
  if (style.opacity < 1) canvas.restore();
}

/// How large the box of [text] is: as wide as it, but no wider than [room], or [width].
Size wordsSize(String text, WordStyle style, {double? width, double room = 130}) {
  final setter = _setWords(text.isEmpty ? ' ' : text, style)
    ..layout(minWidth: (width ?? 0) * _pt, maxWidth: (width ?? room) * _pt);
  // A little over, or rounding pushes the last word to the next row.
  return Size(width ?? setter.width / _pt + 0.6, setter.height / _pt);
}

/// How narrow a box can be before a word of [text] has to be broken.
double narrowest(String text, WordStyle style) {
  final setter = _setWords(text.isEmpty ? ' ' : text, style)..layout();
  final width = setter.minIntrinsicWidth / _pt + 0.6;
  setter.dispose();
  return width;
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
