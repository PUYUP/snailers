import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A round speech bubble, for what's said about something. It takes its colour and size from
/// where it's in, like an [Icon].
class Bubble extends StatelessWidget {
  const Bubble({this.size, this.semanticLabel, super.key});

  final double? size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final around = IconTheme.of(context);
    final color = around.color ?? Theme.of(context).colorScheme.onSurface;
    return Semantics(
      label: semanticLabel,
      child: CustomPaint(
        size: Size.square(size ?? around.size ?? 24),
        painter: _BubblePainter(color.withValues(alpha: color.a * (around.opacity ?? 1))),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // As if it were 24 wide, with lines as thick as those of the icons beside it.
    canvas.scale(size.width / 24);
    const half = 21 * math.pi / 180;
    const corner = math.pi / 4;
    canvas.drawPath(
      Path()
        ..addArc(
          Rect.fromCircle(center: const Offset(11.6, 11.6), radius: 8.8),
          corner + half,
          2 * math.pi - 2 * half,
        )
        ..lineTo(20.6, 20.6)
        ..close(),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_BubblePainter old) => old.color != color;
}
