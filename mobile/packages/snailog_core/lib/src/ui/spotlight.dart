import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Around the thing someone came here for: the page scrolls to it, and a ring draws the eye
/// and stays. Without [on] it's just [child].
class Spotlight extends StatefulWidget {
  const Spotlight({
    required this.on,
    required this.child,
    this.radius = 18,
    this.inside = false,
    super.key,
  });

  final bool on;
  final double radius;

  /// Where there's no room around it, like a row in a list.
  final bool inside;
  final Widget child;

  @override
  State<Spotlight> createState() => _SpotlightState();
}

class _SpotlightState extends State<Spotlight> with SingleTickerProviderStateMixin {
  AnimationController? _ring;

  @override
  void initState() {
    super.initState();
    if (widget.on) _start();
  }

  @override
  void didUpdateWidget(Spotlight old) {
    super.didUpdateWidget(old);
    if (widget.on && !old.on) _start();
  }

  void _start() {
    final ring = _ring ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    // Once it has a place on the page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final still = MediaQuery.disableAnimationsOf(context);
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignment: 0.4,
          duration: still ? Duration.zero : const Duration(milliseconds: 500),
          curve: Curves.easeInOutCubic,
        ),
      );
      still ? ring.value = 1 : unawaited(ring.forward(from: 0));
    });
  }

  @override
  void dispose() {
    _ring?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ring = _ring;
    if (!widget.on || ring == null) return widget.child;
    return Semantics(
      selected: true,
      child: CustomPaint(
        foregroundPainter: _RingPainter(
          ring,
          Theme.of(context).colorScheme.tertiary,
          widget.radius,
          inside: widget.inside,
        ),
        child: widget.child,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.time, this.color, this.radius, {required this.inside}) : super(repaint: time);

  final Animation<double> time;
  final Color color;
  final double radius;
  final bool inside;

  @override
  void paint(Canvas canvas, Size size) {
    void ring(double out, double width, double alpha) => canvas.drawRRect(
      RRect.fromRectAndRadius((Offset.zero & size).inflate(out), Radius.circular(radius + out)),
      Paint()
        ..color = color.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
    // After the scroll has brought it here, two waves go out from it.
    final waves = ((time.value - 0.3) / 0.7).clamp(0.0, 1.0) * 2;
    final wave = waves % 1;
    if (waves > 0 && waves < 2) {
      ring(inside ? -4 - 6 * wave : 2 + 14 * wave, 5 * (1 - wave), 0.7 * (1 - wave));
    }
    ring(inside ? -3 : 1, inside ? 3 : 4, 1);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.color != color || old.radius != radius;
}
