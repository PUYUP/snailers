import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'snail.dart';

/// Named steps along a dashed trail, and a snail that walks to the current one. A step
/// already passed can be tapped to go back to it.
class SnailTrail extends StatelessWidget {
  const SnailTrail({
    required this.steps,
    required this.current,
    required this.onGoTo,
    this.anyOrder = false,
    super.key,
  });

  final List<({String name, IconData icon})> steps;
  final int current;
  final ValueChanged<int>? onGoTo;

  /// Every step is filled in already: none has to come first, and any can be tapped.
  final bool anyOrder;

  static const _stop = 40.0;
  static const _snail = 46.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      label: 'Step ${current + 1} of ${steps.length}: ${steps[current].name}',
      child: SizedBox(
        height: 84,
        child: LayoutBuilder(
          builder: (context, box) {
            final gap = (box.maxWidth - _stop) / math.max(1, steps.length - 1);
            double at(num step) => _stop / 2 + gap * step;
            return TweenAnimationBuilder<double>(
              tween: Tween(end: current.toDouble()),
              duration: still ? Duration.zero : const Duration(milliseconds: 850),
              curve: Curves.easeInOutCubic,
              builder: (context, step, stops) {
                final away = current - step;
                // It bobs while it walks, and looks where it's going.
                final bob = still ? 0.0 : math.sin(step * math.pi * 6).abs() * 3;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _TrailPainter(
                          from: at(0),
                          to: at(steps.length - 1),
                          walked: at(anyOrder ? 0 : step),
                          y: 84 - _stop / 2,
                          done: colors.tertiary,
                          ahead: colors.outline,
                        ),
                      ),
                    ),
                    stops!,
                    Positioned(
                      left: at(step) - _snail / 2,
                      bottom: _stop + 1 + bob,
                      child: Transform.flip(
                        flipX: away < -0.01,
                        child: const ExcludeSemantics(child: Snail(width: _snail)),
                      ),
                    ),
                  ],
                );
              },
              child: Stack(
                children: [
                  for (final (index, step) in steps.indexed)
                    Positioned(
                      left: at(index) - _stop / 2,
                      bottom: 0,
                      child: _Stop(
                        icon: step.icon,
                        passed: !anyOrder && index < current,
                        here: index == current,
                        tip: anyOrder ? step.name : 'Back to ${step.name.toLowerCase()}',
                        onTap: (anyOrder ? index != current : index < current) && onGoTo != null
                            ? () => onGoTo!(index)
                            : null,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Stop extends StatelessWidget {
  const _Stop({
    required this.tip,
    required this.icon,
    required this.passed,
    required this.here,
    required this.onTap,
  });

  final String tip;
  final IconData icon;
  final bool passed;
  final bool here;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (fill, ink) = here
        ? (colors.onSurface, colors.surface)
        : passed
        ? (colors.tertiary, colors.onTertiary)
        : (colors.surfaceContainerLow, colors.onSurfaceVariant);
    final stop = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: SnailTrail._stop,
      height: SnailTrail._stop,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: passed || here ? fill : colors.outline, width: 1.5),
      ),
      child: Icon(passed ? Icons.check_rounded : icon, size: 20, color: ink),
    );
    if (onTap == null) return ExcludeSemantics(child: stop);
    return Tooltip(
      message: tip,
      child: InkWell(onTap: onTap, customBorder: const CircleBorder(), child: stop),
    );
  }
}

class _TrailPainter extends CustomPainter {
  const _TrailPainter({
    required this.from,
    required this.to,
    required this.walked,
    required this.y,
    required this.done,
    required this.ahead,
  });

  final double from;
  final double to;
  final double walked;
  final double y;
  final Color done;
  final Color ahead;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3
      ..color = ahead;
    for (var x = from; x < to; x += 11) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, to), y), line);
    }
    canvas.drawLine(
      Offset(from, y),
      Offset(walked, y),
      line
        ..color = done
        ..strokeWidth = 5,
    );
  }

  @override
  bool shouldRepaint(_TrailPainter old) =>
      old.walked != walked || old.to != to || old.done != done || old.ahead != ahead;
}
