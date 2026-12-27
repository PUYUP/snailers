import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:material_ui/material_ui.dart';

import 'editor.dart';
import 'paint.dart';
import 'shelf.dart';
import 'things.dart';

/// The bare paper of a page, the way it lies in a book.
void paintPaper(Canvas canvas, Size page, Paper paper) {
  final sheet = RRect.fromRectAndRadius(Offset.zero & page, const Radius.circular(2.5));
  canvas
    ..drawRRect(
      sheet.shift(const Offset(0, 1.6)),
      Paint()
        ..color = const Color(0x55462A0A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
    )
    ..drawRRect(sheet, Paint()..color = paper.color)
    ..save()
    ..clipRRect(sheet);
  final light = paper.color.computeLuminance() > 0.9;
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
      for (var y = 5.0; y < page.height; y += 5) {
        for (var x = 5.0; x < page.width; x += 5) {
          canvas.drawRect(Rect.fromCircle(center: Offset(x, y), radius: 0.22), ink);
        }
      }
    case Ruling.lines:
      for (var y = 20.0; y < page.height - 6; y += 7.5) {
        canvas.drawLine(Offset(0, y), Offset(page.width, y), ink);
      }
    case Ruling.grid:
      for (var y = 5.0; y < page.height; y += 5) {
        canvas.drawLine(Offset(0, y), Offset(page.width, y), ink);
      }
      for (var x = 5.0; x < page.width; x += 5) {
        canvas.drawLine(Offset(x, 0), Offset(x, page.height), ink);
      }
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

/// The page and all that lies still on it.
class PagePainter extends CustomPainter {
  PagePainter(CanvasEditor editor)
    : things = editor.things,
      paper = editor.paper,
      book = editor.book,
      scale = editor.scale,
      origin = editor.origin,
      pictures = editor.picture,
      age = drawnAgain,
      lifted = editor.lifting ? editor.chosen : const {};

  final List<Thing> things;
  final Paper paper;
  final BookSize book;
  final double scale;
  final Offset origin;
  final Pictures pictures;
  final int age;
  final Set<String> lifted;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    paintPaper(canvas, book.page, paper);
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & book.page, const Radius.circular(2.5)));
    for (final thing in things) {
      if (!lifted.contains(thing.id)) paintThing(canvas, thing, pictures);
    }
  }

  @override
  bool shouldRepaint(PagePainter old) =>
      old.age != age ||
      old.scale != scale ||
      old.origin != origin ||
      old.book != book ||
      !identical(old.paper, paper) ||
      !setEquals(old.lifted, lifted) ||
      (lifted.isEmpty
          ? !identical(old.things, things)
          : !listEquals(
              [...old.things.where((thing) => !lifted.contains(thing.id))],
              [...things.where((thing) => !lifted.contains(thing.id))],
            ));
}

/// What moves: things held up, tape being pulled, a line being drawn, what's chosen.
class HandPainter extends CustomPainter {
  HandPainter(this.editor) : super(repaint: editor);

  final CanvasEditor editor;

  static const _brown = Color(0xFF84492A);
  static const _yellow = Color(0xFFFFBB2C);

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
    if (editor.drawing case final stroke?) paintStroke(canvas, stroke, live: true);
    if (editor.framing case final box?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(1.6)),
        Paint()
          ..color = editor.frameColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6,
      );
    }
    canvas.restore();
    if (editor.pulled case final tape?) paintPulled(canvas, tape);
    canvas.restore();

    if (editor.pulled case final tape?) _measure(canvas, size, tape);
    if (editor.picking case final box?) {
      final rect = Rect.fromPoints(editor.toScreen(box.topLeft), editor.toScreen(box.bottomRight));
      canvas
        ..drawRect(rect, Paint()..color = _yellow.withValues(alpha: 0.22))
        ..drawPath(_dashed(Path()..addRect(rect)), _line(1.6));
    }
    if (!editor.lifting && editor.pulled == null && editor.drawing == null) _choice(canvas);
  }

  static Paint _line(double width, [Color color = _brown]) => Paint()
    ..color = color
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
    if (all.isEmpty) return;
    Path around(List<Offset> corners) =>
        Path()..addPolygon([for (final corner in corners) editor.toScreen(corner)], true);
    if (all.length > 1) {
      for (final thing in all) {
        canvas.drawPath(around(thing.corners), _line(1));
      }
    }
    final locked = editor.allLocked;
    final color = locked ? const Color(0xFF8A7A6C) : _brown;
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
    for (final handle in editor.handles) {
      canvas
        ..drawCircle(editor.toScreen(handle), 6, Paint()..color = _yellow)
        ..drawCircle(editor.toScreen(handle), 6, _line(1.8));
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
    super.key,
  });

  final Leaf leaf;
  final BookSize size;
  final Pictures pictures;
  final double height;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size(height * size.width / size.height, height),
      painter: _ThumbPainter(leaf, size, pictures, drawnAgain),
    ),
  );
}

class _ThumbPainter extends CustomPainter {
  const _ThumbPainter(this.leaf, this.book, this.pictures, this.age);

  final Leaf leaf;
  final BookSize book;
  final Pictures pictures;
  final int age;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / book.height);
    paintPaper(canvas, book.page, leaf.paper);
    canvas.clipRect(Offset.zero & book.page);
    for (final thing in leaf.things) {
      paintThing(canvas, thing, pictures);
    }
  }

  @override
  bool shouldRepaint(_ThumbPainter old) =>
      old.age != age || !identical(old.leaf, leaf) || old.book != book;
}
