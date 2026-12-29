import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'paint.dart' show Pictures;
import 'shelf.dart';
import 'turned_frame.dart';

/// The outline of a book from the front, on [page] in millimetres.
RRect coverShape(Size page) => RRect.fromRectAndCorners(
  Offset.zero & page,
  topLeft: const Radius.circular(3),
  bottomLeft: const Radius.circular(3),
  topRight: const Radius.circular(7),
  bottomRight: const Radius.circular(7),
);

/// A book from the front as it was made, without what was stuck on it: [page] is its size in
/// millimetres. While it's being made [photo] is the whole photo, and [frame] what's seen of it.
/// [flat] for the printer: up to the corners, without a shadow.
void paintCover(
  Canvas canvas,
  Size page,
  Cover cover,
  String name,
  Pictures pictures, {
  required bool named,
  ui.Image? photo,
  TurnedFrame? frame,
  bool flat = false,
}) {
  final all = Offset.zero & page;
  final shape = flat ? RRect.fromRectAndRadius(all, Radius.zero) : coverShape(page);
  if (!flat) {
    canvas.drawRRect(
      // With the same corners all around it's drawn in one go: there can be a shelf full of them.
      RRect.fromRectAndRadius(all.shift(const Offset(0, 2)), const Radius.circular(5)),
      Paint()
        ..color = const Color(0x554A3420)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
    );
  }
  canvas
    ..save()
    ..clipRRect(shape)
    ..drawRect(all, Paint()..color = cover.color);
  final hasPhoto = photo != null || cover.photo != null;
  final smooth = Paint()..filterQuality = FilterQuality.medium;
  if (photo != null) {
    paintTurned(canvas, photo, frame!, all);
  } else if (cover.photo case final id?) {
    if (pictures(id) case final picture?) {
      canvas.drawImageRect(
        picture,
        Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
        all,
        smooth,
      );
    }
  } else {
    _paintPrint(canvas, page, cover);
  }
  if (cover.sticker case final id?) {
    if (pictures(id) case final picture?) _paintSticker(canvas, page, cover, picture, named: named);
  }
  // A photo leaves the spine in the colour of the book.
  final spine = hasPhoto ? page.width * 0.1 : 0.0;
  canvas
    ..drawRect(Rect.fromLTWH(0, 0, spine, page.height), Paint()..color = cover.color)
    ..drawRect(Rect.fromLTWH(spine, 0, 6.5, page.height), Paint()..color = const Color(0x29000000))
    ..drawRect(
      Rect.fromLTWH(page.width - 12, 0, 3.2, page.height),
      Paint()..color = const Color(0x471E0F05),
    );
  if (named) _paintName(canvas, page, name);
  canvas.restore();
}

void _paintName(Canvas canvas, Size page, String name) {
  final label = Rect.fromLTWH(
    page.width * 0.17,
    page.height * 0.22,
    page.width * 0.64,
    page.height * 0.24,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(label, const Radius.circular(2)),
    Paint()..color = const Color(0xEBFFFAF0),
  );
  final words = TextPainter(
    text: TextSpan(
      text: name,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        package: 'snailog_core',
        fontSize: 14,
        height: 1.15,
        fontWeight: FontWeight.w700,
        color: Color(0xFF3C230F),
      ),
    ),
    maxLines: 2,
    ellipsis: '…',
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: label.width - 10);
  words
    ..paint(canvas, label.center - words.size.center(Offset.zero))
    ..dispose();
}

void _paintPrint(Canvas canvas, Size size, Cover cover) {
  final step = size.width / 9;
  final ink = Paint()
    ..color = cover.color.computeLuminance() > 0.5
        ? const Color(0x33462A0A)
        : const Color(0x47FFFFFF);
  switch (cover.print) {
    case CoverPrint.none:
      break;
    case CoverPrint.dots:
      canvas.drawPoints(
        ui.PointMode.points,
        [
          for (var row = 0; row * step < size.height + step; row++)
            for (var x = row.isEven ? step / 2 : step; x < size.width + step; x += step)
              Offset(x, step / 2 + row * step),
        ],
        ink
          ..strokeWidth = step * 0.34
          ..strokeCap = StrokeCap.round,
      );
    case CoverPrint.stripes:
      for (var x = step / 2; x < size.width; x += step) {
        canvas.drawRect(Rect.fromLTWH(x, 0, step * 0.42, size.height), ink);
      }
    case CoverPrint.checks:
      for (var x = step / 2; x < size.width; x += step * 1.4) {
        canvas.drawRect(Rect.fromLTWH(x, 0, step * 0.7, size.height), ink);
      }
      for (var y = step / 2; y < size.height; y += step * 1.4) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, step * 0.7), ink);
      }
  }
}

void _paintSticker(Canvas canvas, Size size, Cover cover, ui.Image picture, {required bool named}) {
  void put(Offset middle, double side, double turn) {
    final whole = Size(picture.width.toDouble(), picture.height.toDouble());
    final fitted = whole * (side / whole.longestSide);
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..rotate(turn)
      ..drawImageRect(
        picture,
        Offset.zero & whole,
        Rect.fromCenter(center: Offset.zero, width: fitted.width, height: fitted.height),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..restore();
  }

  if (!cover.scattered) {
    // Below the name, or in the middle without one.
    final side = math.min(size.width * 0.56, size.height * (named ? 0.4 : 0.56));
    return put(Offset(size.width * 0.49, size.height * (named ? 0.71 : 0.5)), side, -0.05);
  }
  final apart = size.width / 3.4;
  for (var row = 0; (row - 0.5) * apart < size.height; row++) {
    for (var column = 0; column < 5; column++) {
      put(
        Offset((column + (row.isEven ? 0.4 : -0.1)) * apart, (row + 0.35) * apart),
        apart * 0.56,
        const [-0.25, 0.18, 0.05, -0.1, 0.3][(row * 2 + column) % 5],
      );
    }
  }
}
