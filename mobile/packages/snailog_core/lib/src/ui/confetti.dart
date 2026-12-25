import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A burst of paper scraps over the whole app, falling away by itself. It stays while the
/// page under it changes, so nobody has to wait for it.
void celebrate(BuildContext context) {
  if (MediaQuery.disableAnimationsOf(context)) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: _Confetti(
        onDone: () => entry
          ..remove()
          ..dispose(),
      ),
    ),
  );
  overlay.insert(entry);
}

class _Confetti extends StatefulWidget {
  const _Confetti({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900))
    ..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.infinite, painter: _ConfettiPainter(_time)),
  );
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.time) : super(repaint: time);

  final Animation<double> time;

  static const _colors = [
    Color(0xFFF2937E),
    Color(0xFF8DB36B),
    Color(0xFFA08BE0),
    Color(0xFFFFBB2C),
    Color(0xFF6FAFB8),
    Color(0xFFE5766F),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final random = math.Random(7); // the same scraps in every frame
    final paint = Paint()..color = Colors.black.withValues(alpha: 1 - Curves.easeIn.transform(t));
    for (var i = 0; i < 90; i++) {
      // Two bursts, from the lower corners towards the middle.
      final left = i.isEven;
      final angle = -math.pi / 2 + (left ? 1 : -1) * (0.1 + random.nextDouble() * 0.7);
      final speed = size.height * (0.75 + random.nextDouble() * 0.75);
      final spin = (random.nextDouble() - 0.5) * 16;
      final flutter = random.nextDouble() * 6;
      final width = 7 + random.nextDouble() * 9;
      final x = (left ? 0 : size.width) + math.cos(angle) * speed * t * 0.9;
      final y = size.height * 0.86 + math.sin(angle) * speed * t + size.height * 1.15 * t * t;
      canvas
        ..save()
        ..translate(x + math.sin(t * 9 + flutter) * 8, y)
        ..rotate(spin * t + flutter)
        ..scale(1, math.cos(t * 12 + flutter).abs() * 0.8 + 0.2);
      final rect = Rect.fromCenter(center: Offset.zero, width: width, height: width * 0.6);
      final color = _colors[i % _colors.length].withValues(alpha: paint.color.a);
      if (i % 5 == 0) {
        canvas.drawCircle(Offset.zero, width / 2.6, paint..color = color);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(1.5)),
          paint..color = color,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => false;
}
