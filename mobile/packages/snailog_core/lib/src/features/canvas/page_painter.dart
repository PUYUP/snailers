import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart' hide Ink;

import 'cover.dart';
import 'editor.dart';
import 'paint.dart';
import 'paper_photo.dart' show paperPart;
import 'photo_cuts.dart' show edgeOf;
import 'shelf.dart';
import 'things.dart';
import '../../theme/palette.dart';

/// The bare paper of a page, the way it lies in a book; [flat] for the printer: up to the
/// corners, without a shadow.
void paintPaper(Canvas canvas, Size page, Paper paper, Pictures pictures, {bool flat = false}) {
  final sheet = RRect.fromRectAndRadius(
    Offset.zero & page,
    flat ? Radius.zero : const Radius.circular(2.5),
  );
  final photo = photoPaperOf(paper.photo);
  if (!flat) {
    canvas.drawRRect(
      sheet.shift(const Offset(0, 1.6)),
      Paint()
        ..color = const Color(0x55462A0A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
    );
  }
  canvas
    ..drawRRect(sheet, Paint()..color = photo == null ? paper.color : PhotoPaper.under)
    ..save()
    ..clipRRect(sheet);
  if (photo != null) {
    if (pictures(photo.picture) case final picture?) {
      canvas.drawImageRect(
        picture,
        paperPart(Size(picture.width.toDouble(), picture.height.toDouble()), page),
        Offset.zero & page,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = const Color(0xFF000000).withValues(alpha: photo.strength),
      );
    } else {
      canvas.drawColor(photo.color, BlendMode.srcOver);
    }
  }
  final light = paper.look.computeLuminance() > 0.9;
  final ink = Paint()
    ..color = paper.isDark
        ? const Color(0x6BFFF8EB)
        : light
        ? const Color(0xFFCDBFAE)
        : const Color(0x614B2D14)
    ..strokeWidth = 0.16;
  switch (paper.ruling) {
    case Ruling.none:
      break;
    case Ruling.dots:
      // All at once: a thousand by themselves, for each stage of a page, is more than the
      // graphics chip of a phone gets done in time. It gives up then, and the screen freezes.
      canvas.drawPoints(
        ui.PointMode.points,
        [
          for (var y = 5.0; y < page.height; y += 5)
            for (var x = 5.0; x < page.width; x += 5) Offset(x, y),
        ],
        ink
          ..strokeWidth = 0.44
          ..strokeCap = StrokeCap.square,
      );
    case Ruling.lines:
      canvas.drawPoints(ui.PointMode.lines, [
        for (var y = 20.0; y < page.height - 6; y += 7.5) ...[Offset(0, y), Offset(page.width, y)],
      ], ink);
    case Ruling.grid:
      canvas.drawPoints(ui.PointMode.lines, [
        for (var y = 5.0; y < page.height; y += 5) ...[Offset(0, y), Offset(page.width, y)],
        for (var x = 5.0; x < page.width; x += 5) ...[Offset(x, 0), Offset(x, page.height)],
      ], ink);
  }
  // Towards the back of the book.
  const fold = Rect.fromLTWH(0, 0, 9, 1000);
  canvas
    ..drawRect(
      Rect.fromLTWH(0, 0, 9, page.height),
      Paint()
        ..shader = const LinearGradient(colors: [Color(0x335A3C1E), Color(0x005A3C1E)])
            .createShader(fold),
    )
    ..restore();
}

/// The page and all that lies still on it. It's painted once and kept as a picture, so that a
/// moving finger only costs what moves.
class PagePainter extends CustomPainter {
  PagePainter(this.editor, this.density) : super(repaint: Listenable.merge([editor, editor.hand]));

  final CanvasEditor editor;

  /// Dots of the screen to a point.
  final double density;

  static final _kept = Expando<PagePicture>();

  /// The pictures kept can be lost while the app is away, and take much memory.
  static void forget(CanvasEditor editor) {
    _kept[editor]?.dispose();
    _kept[editor] = null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!editor.ready) return;
    canvas.clipRect(Offset.zero & size);
    (_kept[editor] ??= PagePicture()).paint(canvas, size, editor, density);
  }

  @override
  bool shouldRepaint(PagePainter old) => old.editor != editor || old.density != density;
}

/// The page as a picture: all of it as large as it fits on the screen, and when it's looked at
/// from nearby, also just what's seen, sharp.
class PagePicture {
  final _whole = _Layer();
  final _near = _Layer();

  // Around the page, for its shadow.
  static const _around = 8.0;

  void dispose() {
    _whole.dispose();
    _near.dispose();
  }

  void paint(Canvas canvas, Size size, CanvasEditor editor, double density) {
    final lifted = editor.lifting ? editor.chosen : const <String>{};
    final things = lifted.isEmpty
        ? editor.things
        : [...editor.things.where((thing) => !lifted.contains(thing.id))];
    final page = editor.book.page;
    Offset snapped(Offset at) =>
        Offset((at.dx * density).round() / density, (at.dy * density).round() / density);

    if (editor.scale > editor.fitScale * 1.02 && !editor.zooming) {
      _near.show(
        things,
        editor,
        dots: size * density,
        scale: editor.scale * density,
        origin: editor.origin * density,
      );
      _near.draw(canvas, Offset.zero & size, sharp: true);
      return;
    }
    final fine = editor.fitScale * density;
    _whole.show(
      things,
      editor,
      dots: Size(page.width + _around * 2, page.height + _around * 2) * fine,
      scale: fine,
      origin: const Offset(_around, _around) * fine,
    );
    final still = (editor.scale - editor.fitScale).abs() < 0.0001;
    final at = editor.origin - const Offset(_around, _around) * editor.scale;
    final part = editor.scale * density;
    _whole.draw(
      canvas,
      (still ? snapped(at) : at) & (_whole.size / fine * part / density),
      sharp: still,
    );
  }
}

/// What the page was last painted for, to tell why a picture took long.
String lastPainted = '';

/// All that [thing] may colour: its shadow, its glow and its torn ends too.
Rect reachOf(Thing thing) => thing.bounds.inflate(switch (thing) {
  Ink(:final strokes, :final pose) =>
    2 + pose.scale * 3 * strokes.fold(0, (most, one) => math.max(most, one.width)),
  Words(:final style, :final pose) => 3 + pose.scale * style.size * 1.6,
  final Photo photo => 4 + photo.pose.scale * edgeOf(photo),
  Frame(:final wide) => 4 + wide / 2,
  Tape() || Sticker() => 4,
});

class _Layer {
  ui.Image? _image;
  List<Thing> _things = const [];
  Object? _view;

  Size get size => Size(_image!.width.toDouble(), _image!.height.toDouble());

  void dispose() {
    _image?.dispose();
    _image = null;
  }

  void draw(Canvas canvas, Rect rect, {required bool sharp}) => canvas.drawImageRect(
    _image!,
    Offset.zero & size,
    rect,
    Paint()..filterQuality = sharp ? FilterQuality.none : FilterQuality.medium,
  );

  void show(
    List<Thing> things,
    CanvasEditor editor, {
    required Size dots,
    required double scale,
    required Offset origin,
  }) {
    final view = (dots, scale, origin, editor.book, editor.paper, editor.cover?.cover, drawnAgain);
    final same = view == _view && _image != null;
    if (same && listEquals(things, _things)) return;

    void onPage(Canvas canvas, void Function() draw) {
      canvas
        ..save()
        ..translate(origin.dx, origin.dy)
        ..scale(scale);
      draw();
      canvas.restore();
    }

    final page = editor.book.page;
    final sheet = editor.cover == null
        ? RRect.fromRectAndRadius(Offset.zero & page, const Radius.circular(2.5))
        : coverShape(page);
    final (width, height) = (dots.width.ceil(), dots.height.ceil());
    final old = _image;
    final added = same ? _added(things) : null;
    final other = same && added == null ? _otherPart(things) : null;
    if (added != null) {
      // Only something new on top: the rest is there already.
      final (:line, :fresh) = added;
      _image = paintedInGoes(
        width,
        height,
        inGoes(fresh),
        first: (canvas) => canvas.drawImage(old!, Offset.zero, Paint()),
        (canvas, some) => onPage(canvas, () {
          canvas.clipRRect(sheet);
          if (line != null) paintStroke(canvas, line, pictures: editor.picture);
          for (final thing in some) {
            paintThing(canvas, thing, editor.picture);
          }
        }),
      );
      lastPainted = 'added';
    } else {
      final all = Offset.zero & dots;
      var part = all;
      if (other != null) {
        // The part where something came, went or moved; the rest stays as it is.
        final spot = Rect.fromPoints(
          other.topLeft * scale + origin,
          other.bottomRight * scale + origin,
        );
        part = Rect.fromLTRB(
          spot.left.floorToDouble(),
          spot.top.floorToDouble(),
          spot.right.ceilToDouble(),
          spot.bottom.ceilToDouble(),
        ).intersect(all);
        if (part.isEmpty) part = Rect.zero;
      }
      final seen = Rect.fromPoints(
        (part.topLeft - origin) / scale,
        (part.bottomRight - origin) / scale,
      );
      final here = [...things.where((thing) => reachOf(thing).overlaps(seen))];
      final goes = inGoes(here);
      _image = paintedInGoes(
        width,
        height,
        goes,
        first: (canvas) {
          if (other != null) {
            canvas
              ..drawImage(old!, Offset.zero, Paint())
              ..clipRect(part, doAntiAlias: false)
              ..drawColor(const Color(0x00000000), BlendMode.clear);
          }
          onPage(canvas, () {
            if (editor.cover case final book?) {
              paintCover(
                canvas,
                page,
                book.cover,
                book.name,
                editor.picture,
                // Room for words of one's own, already before there are any.
                named: book.cover.named ?? false,
              );
            } else {
              paintPaper(canvas, page, editor.paper, editor.picture);
            }
          });
        },
        (canvas, some) {
          canvas
            ..save()
            ..clipRect(part, doAntiAlias: false);
          onPage(canvas, () {
            canvas.clipRRect(sheet);
            for (final thing in some) {
              paintThing(canvas, thing, editor.picture);
            }
          });
          canvas.restore();
        },
      );
      lastPainted =
          '${goes.length > 1 ? '${goes.length} goes for the ' : ''}'
          '${other == null ? 'whole' : 'part'} of ${here.length}';
    }
    old?.dispose();
    _things = things;
    _view = view;
  }

  /// Where [things] looks otherwise than what's there. Null if that's not known.
  Rect? _otherPart(List<Thing> things) {
    final (was, now) = (
      Set<Thing>.identity()..addAll(_things),
      Set<Thing>.identity()..addAll(things),
    );
    final others = [
      ..._things.where((thing) => !now.contains(thing)),
      ...things.where((thing) => !was.contains(thing)),
    ];
    final (before, after) = ([..._things.where(now.contains)], [...things.where(was.contains)]);
    // Laid over or under each other otherwise: all from the first to the last that differs.
    var (from, to) = (0, before.length);
    while (from < to && identical(before[from], after[from])) {
      from++;
    }
    while (to > from && identical(before[to - 1], after[to - 1])) {
      to--;
    }
    others.addAll(before.sublist(from, to));
    if (others.isEmpty) return null;
    return others.map(reachOf).reduce((a, b) => a.expandToInclude(b));
  }

  /// What [things] has more than what's there, if all of that is still the same: things on top,
  /// or a line in the last one.
  ({Stroke? line, List<Thing> fresh})? _added(List<Thing> things) {
    final before = _things.length;
    if (things.length < before || things.isEmpty) return null;
    for (var i = 0; i < before - 1; i++) {
      if (!identical(things[i], _things[i])) return null;
    }
    if (before == 0 || identical(things[before - 1], _things[before - 1])) {
      return (line: null, fresh: things.sublist(before));
    }
    // One more line of the same word.
    if (things.length == before) {
      if ((_things.last, things.last) case (final Ink old, final Ink now)
          when old.id == now.id && now.strokes.length == old.strokes.length + 1 && now.isDrawn) {
        return (line: now.onPage.last, fresh: const []);
      }
    }
    return null;
  }
}

/// Where the tip of a stylus is, and how much it covers, before it touches the page.
class TipPainter extends CustomPainter {
  TipPainter(this.editor, this.palette) : super(repaint: editor.hovering);

  final CanvasEditor editor;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final at = editor.hovering.value;
    if (at == null) return;
    final reach = math.max(2.5, editor.reach * editor.scale);
    Paint ring(double width, Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    // To be seen on dark paper and on light.
    canvas
      ..drawCircle(at, reach, ring(3, const Color(0xB3FFFFFF)))
      ..drawCircle(at, reach, ring(1.2, palette.accent));
  }

  @override
  bool shouldRepaint(TipPainter old) => old.editor != editor || old.palette != palette;
}

/// What moves: things held up, tape being pulled, a line being drawn, what's chosen.
class HandPainter extends CustomPainter {
  HandPainter(this.editor, this.palette) : super(repaint: Listenable.merge([editor, editor.hand]));

  final CanvasEditor editor;

  /// What's around a chosen thing is the app's, not the page's.
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (!editor.ready) return;
    canvas
      ..clipRect(Offset.zero & size)
      ..save()
      ..translate(editor.origin.dx, editor.origin.dy)
      ..scale(editor.scale);
    if (editor.lifting) {
      for (final thing in editor.chosenThings) {
        paintThing(canvas, thing, editor.picture);
      }
    }
    canvas
      ..save()
      ..clipRect(Offset.zero & editor.book.page);
    if (editor.drawing case final stroke?) {
      paintStroke(canvas, stroke, live: true, pictures: editor.picture);
    }
    if (editor.framing case final box?) {
      canvas.drawPath(
        frameOutline(FrameForm.box, box, editor.frameCorner),
        Paint()
          ..color = editor.frameEdge ?? editor.frameColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = editor.frameWide,
      );
    }
    if (editor.shape case final loop? when loop.length > 1) {
      final path = Path()..addPolygon(loop, true);
      canvas
        ..drawPath(path, Paint()..color = editor.frameColor.withValues(alpha: 0.35))
        ..drawPath(
          Path()..addPolygon(loop, false),
          Paint()
            ..color = editor.frameColor
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 0.8,
        );
    }
    canvas.restore();
    if (editor.pulled case final tape?) paintPulled(canvas, tape, editor.picture);
    canvas.restore();

    if (editor.pulled case final tape?) _measure(canvas, size, tape);
    if (editor.picking case final box?) {
      final rect = Rect.fromPoints(editor.toScreen(box.topLeft), editor.toScreen(box.bottomRight));
      canvas
        ..drawRect(rect, Paint()..color = palette.button.withValues(alpha: 0.22))
        ..drawPath(_dashed(Path()..addRect(rect)), _line(1.6));
    }
    if ((!editor.lifting || editor.stretching) &&
        editor.pulled == null &&
        editor.drawing == null &&
        editor.shape == null) {
      _choice(canvas);
    }
  }

  Paint _line(double width, [Color? color]) => Paint()
    ..color = color ?? palette.accent
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;

  static Path _dashed(Path path) {
    final dashes = Path();
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 9) {
        dashes.addPath(metric.extractPath(at, at + 5), Offset.zero);
      }
    }
    return dashes;
  }

  void _choice(Canvas canvas) {
    final all = editor.chosenThings;
    // Their corners are looked at: nothing lies on them.
    if (all.isEmpty || editor.cornering) return;
    Path around(List<Offset> corners) =>
        Path()..addPolygon([for (final corner in corners) editor.toScreen(corner)], true);
    if (all.length > 1) {
      for (final thing in all) {
        canvas.drawPath(around(thing.corners), _line(1));
      }
    }
    final locked = editor.allLocked;
    final color = locked ? const Color(0xFF8A7A6C) : palette.accent;
    final single = editor.single;
    if (single is Tape) {
      canvas.save();
      final outline = tapeOutline(single).transform(
        (Matrix4.identity()
              ..translateByDouble(editor.origin.dx, editor.origin.dy, 0, 1)
              ..scaleByDouble(editor.scale, editor.scale, 1, 1))
            .storage,
      );
      canvas
        ..drawPath(_dashed(outline), _line(1.8, color))
        ..restore();
    } else {
      final box = editor.chosenBounds!;
      canvas.drawPath(
        _dashed(
          around(single?.corners ?? [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft]),
        ),
        _line(1.8, color),
      );
    }
    if (locked) return;
    _sides(canvas);
    // The end that's being cut stands out, so it's clear which one that is.
    final here = single is Tape ? editor.endAt : null;
    for (final (index, handle) in editor.handles.indexed) {
      final (color, size) = index == here ? (palette.accent, 9.0) : (palette.button, 6.0);
      canvas
        ..drawCircle(editor.toScreen(handle), size, Paint()..color = color)
        ..drawCircle(editor.toScreen(handle), size, _line(1.8));
    }
  }

  /// A short bar along each side of a box of words, or of a shape.
  void _sides(Canvas canvas) {
    final sides = editor.sides;
    if (sides.isEmpty) return;
    final turn = switch (editor.single) {
      final Boxed boxed => boxed.pose.turn,
      _ => 0.0,
    };
    for (final (index, side) in sides.indexed) {
      final at = editor.toScreen(side);
      final bar = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 22, height: 9),
        const Radius.circular(4.5),
      );
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(turn + (index.isOdd ? math.pi / 2 : 0))
        ..drawRRect(bar, Paint()..color = palette.button)
        ..drawRRect(bar, _line(1.8))
        ..restore();
    }
  }

  /// How long the strip is so far, above the finger.
  void _measure(Canvas canvas, Size size, Tape tape) {
    final words = TextPainter(
      text: TextSpan(
        text: '${tape.length.round()} mm',
        style: const TextStyle(
          fontFamily: 'PlusJakartaSans',
          package: 'snailog_core',
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: Color(0xFF2B211B),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final end = editor.toScreen(tape.line.last);
    final reach = tape.width * editor.scale / 2 + 48;
    final at = Offset(
      end.dx.clamp(48, size.width - 48),
      end.dy - reach < 20 ? end.dy + reach : end.dy - reach,
    );
    final pill = Rect.fromCenter(center: at, width: words.width + 28, height: 34);
    canvas.drawRRect(
      RRect.fromRectAndRadius(pill, const Radius.circular(17)),
      Paint()..color = Colors.white,
    );
    words
      ..paint(canvas, at - Offset(words.width / 2, words.height / 2))
      ..dispose();
  }

  @override
  bool shouldRepaint(HandPainter old) => true;
}

/// A page in small.
class LeafThumb extends StatelessWidget {
  const LeafThumb({
    required this.leaf,
    required this.size,
    required this.pictures,
    this.height = 112,
    this.news,
    super.key,
  });

  final Leaf leaf;
  final BookSize size;
  final Pictures pictures;

  /// Rings when a picture has come.
  final Listenable? news;
  final double height;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size(height * size.width / size.height, height),
      painter: _ThumbPainter(leaf, size, pictures, drawnAgain, news),
    ),
  );
}

class _ThumbPainter extends CustomPainter {
  const _ThumbPainter(this.leaf, this.book, this.pictures, this.age, Listenable? news)
    : super(repaint: news);

  final Leaf leaf;
  final BookSize book;
  final Pictures pictures;
  final int age;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / book.height);
    paintPaper(canvas, book.page, leaf.paper, pictures);
    canvas.clipRect(Offset.zero & book.page);
    for (final thing in leaf.things) {
      paintThing(canvas, thing, pictures);
    }
  }

  @override
  bool shouldRepaint(_ThumbPainter old) =>
      old.age != age || !identical(old.leaf, leaf) || old.book != book;
}
