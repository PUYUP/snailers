import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../../i18n/tr.dart';

/// A journal page on a kraft table, drawn. [step] 1 to 4: how far it has got.
class JournalDrawing extends StatelessWidget {
  const JournalDrawing({this.step = 4, super.key});

  final int step;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: CustomPaint(size: const Size(150, 206), painter: _JournalPainter(step)),
    ),
  );
}

class _JournalPainter extends CustomPainter {
  const _JournalPainter(this.step);

  final int step;

  static TextPainter _written() => TextPainter(
    text: TextSpan(
      text: tr('Botanical spread'),
      style: AppTheme.handwriting.copyWith(fontSize: 15, height: 1, color: AppTheme.ink),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    Paint fill(Color color) => Paint()..color = color;
    canvas
      ..drawRect(Offset.zero & size, fill(const Color(0xFFCDB38E)))
      ..save()
      ..translate(75, 103)
      ..rotate(-0.025)
      ..translate(-60, -86);
    const page = Rect.fromLTWH(0, 0, 120, 172);
    canvas.drawRRect(
      RRect.fromRectAndRadius(page, const Radius.circular(3)),
      fill(const Color(0xFFFFFAEC)),
    );
    for (var y = 8.0; y < 170; y += 9) {
      for (var x = 7.0; x < 118; x += 9) {
        canvas.drawCircle(Offset(x, y), 0.5, fill(const Color(0x33806A50)));
      }
    }
    void turned(Offset at, double angle, VoidCallback draw) {
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(angle);
      draw();
      canvas.restore();
    }

    turned(const Offset(36, 62), -0.08, () {
      canvas.drawRect(const Rect.fromLTWH(-24, -21, 58, 42), fill(const Color(0xFFC69C6B)));
    });
    if (step >= 2) {
      turned(const Offset(80, 53), 0.05, () {
        canvas.drawRect(const Rect.fromLTWH(-27, -31, 54, 60), fill(const Color(0xFFD9E9DA)));
        for (final (x, y, angle) in const [
          (-13.0, -14.0, 0.0),
          (11.0, -10.0, 0.5),
          (0.0, 11.0, -0.4),
        ]) {
          _leaf(canvas, Offset(x, y), angle, 11, const Color(0xFF93B79A));
        }
      });
    }
    if (step >= 3) {
      turned(const Offset(58, 19), -0.02, () {
        const tape = Rect.fromLTWH(-48, -5, 74, 10);
        canvas
          ..save()
          ..clipRect(tape)
          ..drawRect(tape, fill(const Color(0xFFF2937E)));
        final stripe = Paint()
          ..color = const Color(0x80FFFFFF)
          ..strokeWidth = 2.5;
        for (var x = -58.0; x < 30; x += 7) {
          canvas.drawLine(Offset(x, 6), Offset(x + 10, -6), stripe);
        }
        canvas.restore();
      });
      turned(const Offset(60, 106), -0.02, () {
        const card = Rect.fromLTWH(-49, -17, 98, 35);
        canvas
          ..drawRect(card.shift(const Offset(0, 1)), fill(const Color(0x22000000)))
          ..drawRect(card, fill(Colors.white));
        final line = Paint()
          ..color = const Color(0xFFD8C7AE)
          ..strokeWidth = 1;
        canvas
          ..drawLine(const Offset(-41, 7), const Offset(34, 7), line)
          ..drawLine(const Offset(-41, 12), const Offset(18, 12), line);
        final words = _written();
        words.paint(canvas, Offset(-words.width / 2, -13));
      });
    }
    if (step >= 4) {
      _flower(canvas, const Offset(17, 44), 11, const Color(0xFFE998B0));
      _flower(canvas, const Offset(100, 138), 12, const Color(0xFFF4A25C));
      _leaf(canvas, const Offset(28, 148), -0.45, 26, const Color(0xFF5E9470));
      _leaf(canvas, const Offset(80, 150), 0.5, 25, const Color(0xFF5E9470));
      canvas.drawPath(_star(const Offset(53, 151), 6.5), fill(const Color(0xFFF0C24F)));
    }
    canvas.restore();
  }

  static void _leaf(Canvas canvas, Offset at, double angle, double long, Color color) {
    final half = long / 2;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(angle)
      ..drawPath(
        Path()
          ..moveTo(0, -half)
          ..quadraticBezierTo(half * 0.85, 0, 0, half)
          ..quadraticBezierTo(-half * 0.85, 0, 0, -half),
        Paint()..color = color,
      )
      ..drawLine(
        Offset(0, -half * 0.5),
        Offset(0, half * 1.25),
        Paint()
          ..color = Color.lerp(color, AppTheme.ink, 0.3)!
          ..strokeWidth = long / 22,
      )
      ..restore();
  }

  static void _flower(Canvas canvas, Offset at, double radius, Color color) {
    Offset petal(int i) => at + Offset.fromDirection(i * 2 * math.pi / 5 - 0.6, radius * 0.55);
    for (var i = 0; i < 5; i++) {
      canvas.drawCircle(petal(i), radius * 0.58, Paint()..color = Colors.white);
    }
    for (var i = 0; i < 5; i++) {
      canvas.drawCircle(petal(i), radius * 0.45, Paint()..color = color);
    }
    canvas.drawCircle(at, radius * 0.3, Paint()..color = const Color(0xFFFFD766));
  }

  static Path _star(Offset at, double radius) => Path()
    ..addPolygon([
      for (var i = 0; i < 10; i++)
        at + Offset.fromDirection(i * math.pi / 5 - math.pi / 2, i.isEven ? radius : radius * 0.48),
    ], true);

  @override
  bool shouldRepaint(_JournalPainter old) => old.step != step;
}
