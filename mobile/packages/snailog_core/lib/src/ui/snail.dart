import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

export 'controls.dart';

const _snailSize = Size(58, 44);

/// The app's mascot, facing right, standing on its bottom edge.
class Snail extends StatelessWidget {
  const Snail({this.width = 58, this.party = false, super.key});

  final double width;

  /// With a paper hat on its shell, which sticks out above it.
  final bool party;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return CustomPaint(
      size: _snailSize * (width / _snailSize.width),
      painter: _SnailPainter(outline: colors.onSurface, shell: AppTheme.orange, party: party),
    );
  }
}

class _SnailPainter extends CustomPainter {
  const _SnailPainter({required this.outline, required this.shell, this.party = false});

  final Color outline;
  final Color shell;
  final bool party;

  static const _skin = Color(0xFFF6C98B);
  static const _swirl = Color(0xFFFFE9CF);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _snailSize.width);
    final line = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final body = Path()
      ..moveTo(3, 41)
      ..relativeCubicTo(8, -1, 8, -7, 16, -7)
      ..relativeLineTo(18, 0)
      ..relativeCubicTo(5, 0, 6, -5, 6, -11)
      ..relativeCubicTo(0, -5, 10, -6, 11, 1)
      ..relativeCubicTo(1, 9, -4, 17, -13, 17)
      ..close();
    canvas
      ..drawPath(body, Paint()..color = _skin)
      ..drawPath(body, line)
      // Feelers, then a smile.
      ..drawLine(const Offset(45, 18), const Offset(43, 9), line)
      ..drawLine(const Offset(52, 18), const Offset(55, 9), line)
      ..drawCircle(const Offset(43, 7), 3.4, Paint()..color = outline)
      ..drawCircle(const Offset(55, 7), 3.4, Paint()..color = outline)
      ..drawPath(
        Path()
          ..moveTo(47, 27)
          ..relativeCubicTo(1, 2, 4, 2, 5, 0),
        Paint()
          ..color = const Color(0xFF2B211B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(const Offset(25, 21), 15, Paint()..color = shell)
      ..drawCircle(const Offset(25, 21), 15, line);

    final swirl = Path();
    for (var step = 0; step <= 60; step++) {
      final t = step / 60;
      final angle = 0.4 + t * 3.4 * math.pi;
      final point = Offset(25 + math.cos(angle) * 9.5 * t, 21.5 + math.sin(angle) * 9.5 * t);
      step == 0 ? swirl.moveTo(point.dx, point.dy) : swirl.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      swirl,
      Paint()
        ..color = _swirl
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (party) _hat(canvas, line);
  }

  void _hat(Canvas canvas, Paint line) {
    final cone = Path()
      ..moveTo(16.5, 8.5)
      ..lineTo(25, -12)
      ..lineTo(33.5, 8.5)
      ..quadraticBezierTo(25, 12.5, 16.5, 8.5)
      ..close();
    final dot = Paint()..color = AppTheme.butter;
    canvas
      ..save()
      ..translate(25, 8)
      ..rotate(-8 * math.pi / 180)
      ..translate(-25, -8)
      ..drawPath(cone, Paint()..color = const Color(0xFF8E7BD8))
      ..drawPath(cone, line)
      ..drawCircle(const Offset(22.6, 4.6), 1.7, dot)
      ..drawCircle(const Offset(27.6, 1.2), 1.7, dot)
      ..drawCircle(const Offset(25, -13), 3.6, Paint()..color = const Color(0xFFF5B63F))
      ..drawCircle(const Offset(25, -13), 3.6, line)
      ..restore();
  }

  @override
  bool shouldRepaint(_SnailPainter old) =>
      old.outline != outline || old.shell != shell || old.party != party;
}
