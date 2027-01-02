/// The reminders that are ready to put on a page, and a page in small for beside what the phone
/// says when it's back.
library;

import 'dart:async' show Completer;
import 'dart:math' as math;
import 'dart:typed_data' show ByteData;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import 'paint.dart' show cutOut;
import 'recall.dart';
import 'shelf.dart' show freshId;
import 'things.dart';

const _brown = Color(0xFF84492A);
const _ink = Color(0xFF2B211A);
const _red = Color(0xFFD9534A);
const _paper = Color(0xFFFFFDF7);

/// What's drawn of each, in units of its own.
Rect _frameOf(RecallLook look) => switch (look) {
  RecallLook.calendar => const Rect.fromLTRB(5.4, 2.4, 42.6, 43.6),
  RecallLook.envelope => const Rect.fromLTRB(3, 10, 45, 40),
  RecallLook.bell => const Rect.fromLTRB(9, 5.4, 39, 42),
  RecallLook.ribbon => const Rect.fromLTWH(0, 0, 100, 30),
  RecallLook.ticket => const Rect.fromLTWH(0, 0, 88, 46),
  RecallLook.hourglass => const Rect.fromLTRB(11, 4, 37, 44),
};

const _long = 330.0, _edge = 15.0;

/// [look] in dots, without the white edge around it.
Size _sizeOf(RecallLook look) {
  final frame = _frameOf(look);
  return frame.size * (_long / frame.longestSide);
}

/// Height to width, with its edge.
double recallRatio(RecallLook look) {
  final Size(:width, :height) = _sizeOf(look);
  return (height + _edge * 2 + 4) / (width + _edge * 2 + 4);
}

/// How [look] lies on a page, cut out with a white edge, with [day] on it.
ui.Image recallPicture(RecallLook look, DateTime? day) {
  final (frame, size) = (_frameOf(look), _sizeOf(look));
  return cutOut(edge: _edge, (canvas) {
    canvas
      ..scale(size.width / frame.width)
      ..translate(-frame.left, -frame.top);
    final on = day ?? DateTime.now();
    switch (look) {
      case RecallLook.calendar:
        _calendar(canvas, on);
      case RecallLook.envelope:
        _envelope(canvas);
      case RecallLook.bell:
        _bell(canvas);
      case RecallLook.ribbon:
        _ribbon(canvas, on);
      case RecallLook.ticket:
        _ticket(canvas, on);
      case RecallLook.hourglass:
        _hourglass(canvas);
    }
  }, size);
}

Paint _fill(Color color) => Paint()..color = color;
Paint _line(Color color, double wide) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = wide
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

/// [text] around [at], smaller when it would be wider than [wide].
void _say(Canvas canvas, String text, Offset at, double size, Color color, double wide) {
  final words = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'PlusJakartaSans',
        package: 'snailog_core',
        fontSize: size,
        height: 1.1,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final scale = math.min(1.0, wide / words.width);
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..scale(scale);
  words
    ..paint(canvas, Offset(-words.width / 2, -words.height / 2))
    ..dispose();
  canvas.restore();
}

void _calendar(Canvas canvas, DateTime day) {
  final sheet = RRect.fromRectAndRadius(
    const Rect.fromLTRB(6, 7, 42, 43),
    const Radius.circular(4),
  );
  canvas
    ..drawRRect(sheet, _fill(_paper))
    ..save()
    ..clipRRect(sheet)
    ..drawRect(const Rect.fromLTRB(6, 7, 42, 19.5), _fill(_red))
    ..restore()
    ..drawRRect(sheet, _line(const Color(0xFFD9CBBE), 0.8))
    ..drawLine(const Offset(15, 4), const Offset(15, 10), _line(_brown, 2.6))
    ..drawLine(const Offset(33, 4), const Offset(33, 10), _line(_brown, 2.6));
  _say(
    canvas,
    shortMonthOfYear(day).toUpperCase(),
    const Offset(24, 14.8),
    6.6,
    const Color(0xFFFFFFFF),
    31,
  );
  _say(canvas, '${day.day}', const Offset(24, 31.4), 19, _ink, 30);
}

void _envelope(Canvas canvas) {
  const line = Color(0xFFC98F4A);
  canvas
    ..drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTRB(4, 11, 44, 39), const Radius.circular(3)),
      _fill(const Color(0xFFF2C98A)),
    )
    ..drawLine(const Offset(5, 37), const Offset(19, 24), _line(line, 1.6))
    ..drawLine(const Offset(43, 37), const Offset(29, 24), _line(line, 1.6));
  final flap = Path()
    ..moveTo(5, 12)
    ..lineTo(24, 28)
    ..lineTo(43, 12)
    ..close();
  final heart = Path()
    ..moveTo(24, 33)
    ..cubicTo(18.5, 29, 16.5, 27, 16.5, 24.4)
    ..cubicTo(16.5, 20.6, 22, 19.6, 24, 23)
    ..cubicTo(26, 19.6, 31.5, 20.6, 31.5, 24.4)
    ..cubicTo(31.5, 27, 29.5, 29, 24, 33)
    ..close();
  canvas
    ..drawPath(flap, _fill(const Color(0xFFF7DCA9)))
    ..drawPath(flap, _line(line, 1.6))
    ..drawPath(heart, _fill(_red));
}

void _bell(Canvas canvas) {
  const dark = Color(0xFF9A5B1E);
  final body = Path()
    ..moveTo(10, 34)
    ..cubicTo(13, 31, 14, 27, 14, 21)
    ..arcToPoint(const Offset(34, 21), radius: const Radius.circular(10))
    ..cubicTo(34, 27, 35, 31, 38, 34)
    ..close();
  canvas
    ..drawArc(
      Rect.fromCircle(center: const Offset(24, 36.6), radius: 4.5),
      0,
      math.pi,
      true,
      _fill(dark),
    )
    ..drawPath(body, _fill(const Color(0xFFF0B23C)))
    ..drawPath(body, _line(dark, 1.8))
    ..drawCircle(const Offset(24, 8.6), 2.7, _fill(dark));
}

void _ribbon(Canvas canvas, DateTime day) {
  canvas.drawPath(
    Path()
      ..moveTo(0, 0)
      ..lineTo(100, 0)
      ..lineTo(91, 15)
      ..lineTo(100, 30)
      ..lineTo(0, 30)
      ..close(),
    _fill(_brown),
  );
  _say(canvas, shortDay(day), const Offset(45.5, 15), 13.5, const Color(0xFFFFFFFF), 80);
}

void _ticket(Canvas canvas, DateTime day) {
  final whole = Path()
    ..addRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 88, 46), const Radius.circular(5)),
    );
  final bites = Path();
  for (final x in const [0.0, 88.0]) {
    bites.addOval(Rect.fromCircle(center: Offset(x, 23), radius: 5));
  }
  canvas.drawPath(
    Path.combine(PathOperation.difference, whole, bites),
    _fill(const Color(0xFFBFD8C0)),
  );
  for (final x in const [11.0, 77.0]) {
    for (var y = 4.0; y < 44; y += 5) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 2), _line(_paper, 1.5));
    }
  }
  _say(canvas, tr('Comes back').toUpperCase(), const Offset(44, 15.4), 8.4, _ink, 58);
  _say(canvas, shortDay(day), const Offset(44, 29.6), 11.6, _ink, 60);
}

void _hourglass(Canvas canvas) {
  const sand = Color(0xFFF0B23C);
  final glass = Path()
    ..moveTo(16, 8)
    ..cubicTo(16, 18, 22, 19, 22, 24)
    ..cubicTo(22, 29, 16, 30, 16, 40)
    ..lineTo(32, 40)
    ..cubicTo(32, 30, 26, 29, 26, 24)
    ..cubicTo(26, 19, 32, 18, 32, 8)
    ..close();
  final above = Path()
    ..moveTo(18.4, 14)
    ..lineTo(29.6, 14)
    ..cubicTo(28.4, 18.4, 25, 19.6, 24, 23.4)
    ..cubicTo(23, 19.6, 19.6, 18.4, 18.4, 14)
    ..close();
  final below = Path()
    ..moveTo(17.3, 39)
    ..cubicTo(18.3, 33.6, 22.4, 32.6, 24, 32.6)
    ..cubicTo(25.6, 32.6, 29.7, 33.6, 30.7, 39)
    ..close();
  canvas
    ..drawPath(glass, _fill(const Color(0xFFE4F0F2)))
    ..drawPath(above, _fill(sand))
    ..drawPath(below, _fill(sand))
    ..drawLine(const Offset(24, 24), const Offset(24, 33), _line(sand, 0.9))
    ..drawPath(glass, _line(_brown, 1.8))
    ..drawLine(const Offset(14, 7), const Offset(34, 7), _line(_brown, 3.8))
    ..drawLine(const Offset(14, 41), const Offset(34, 41), _line(_brown, 3.8));
}

/// [look] on a page with its middle at [spot], [turn]ed a little.
Sticker recallSticker(RecallLook look, DateTime day, Offset spot, {double turn = 0}) {
  final ratio = recallRatio(look);
  const long = 38.0;
  return Sticker(
    id: freshId(),
    picture: look.on(day),
    pose: Pose(spot, turn: turn),
    size: ratio > 1 ? Size(long / ratio, long) : Size(long, long * ratio),
  );
}

/// A picture as it's drawn with, once it's there.
Future<ui.Image> imageFrom(ImageProvider picture, [ImageConfiguration on = .empty]) {
  final done = Completer<ui.Image>();
  final stream = picture.resolve(on);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
      stream.removeListener(listener);
    },
    onError: (error, trace) {
      if (!done.isCompleted) done.completeError(error, trace);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return done.future;
}

/// A page in small on nothing, a little askew: what the phone shows beside its words.
Future<ByteData?> smallPage(ui.Image page) async {
  const side = 256.0;
  final recorder = ui.PictureRecorder();
  final whole = Size(page.width.toDouble(), page.height.toDouble());
  final size = whole * (side * 0.86 / whole.longestSide);
  final sheet = Rect.fromCenter(center: Offset.zero, width: size.width, height: size.height);
  Canvas(recorder)
    ..translate(side / 2, side / 2)
    ..rotate(-0.06)
    ..drawRect(
      sheet.shift(const Offset(0, 3)),
      Paint()
        ..color = const Color(0x66462A0A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    )
    ..drawRect(sheet, _fill(_paper))
    ..drawImageRect(
      page,
      Offset.zero & whole,
      sheet,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..isAntiAlias = true,
    );
  final picture = recorder.endRecording();
  final image = await picture.toImage(side.round(), side.round());
  picture.dispose();
  try {
    return await image.toByteData(format: ui.ImageByteFormat.png);
  } finally {
    image.dispose();
  }
}
